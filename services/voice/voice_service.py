"""ChatFlex's own voice: a small HTTP service around the open-source
Chatterbox Multilingual model (MIT licence) that turns Arabic text into a
24 kHz 16-bit mono WAV.

Only the Laravel API calls it, with a shared bearer token (VOICE_TOKEN).
"""

from __future__ import annotations

import hmac
import io
import os
import re
import threading
import time
import wave
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Literal, Protocol

import numpy as np
from fastapi import Depends, FastAPI, Header, HTTPException, Response
from pydantic import BaseModel, Field

MAX_CHARACTERS = 1600
CHUNK_CHARACTERS = 220
PAUSE_SECONDS = 0.12
VOICE_DIR = Path(os.environ.get("VOICE_DIR", Path(__file__).with_name("voices")))
VOICES = ("female", "male")


@dataclass(frozen=True)
class Style:
    exaggeration: float
    cfg_weight: float
    temperature: float


# How each feeling sounds. Higher exaggeration is livelier; lower cfg_weight
# lets the voice slow down and breathe.
STYLES: dict[str, Style] = {
    "warm": Style(0.55, 0.5, 0.8),
    "happy": Style(0.8, 0.35, 0.85),
    "sad": Style(0.35, 0.55, 0.7),
    "calm": Style(0.4, 0.5, 0.7),
}


class Engine(Protocol):
    sample_rate: int

    def generate(self, text: str, reference: Path, style: Style) -> np.ndarray: ...


class ChatterboxEngine:
    """Loads the model once; one request at a time, as the model is not thread-safe."""

    def __init__(self, device: str | None = None) -> None:
        import torch
        from chatterbox.mtl_tts import ChatterboxMultilingualTTS

        if device is None:
            device = "cuda" if torch.cuda.is_available() else "mps" if torch.backends.mps.is_available() else "cpu"
        threads = int(os.environ.get("VOICE_THREADS", "0"))
        if threads > 0:
            torch.set_num_threads(threads)
        self.model = ChatterboxMultilingualTTS.from_pretrained(device=device)
        self.sample_rate = int(self.model.sr)
        self.device = device

    def generate(self, text: str, reference: Path, style: Style) -> np.ndarray:
        wav = self.model.generate(
            text,
            language_id="ar",
            audio_prompt_path=str(reference),
            exaggeration=style.exaggeration,
            cfg_weight=style.cfg_weight,
            temperature=style.temperature,
        )
        return wav.squeeze().detach().cpu().numpy().astype(np.float32)


def chunks(text: str, limit: int = CHUNK_CHARACTERS) -> list[str]:
    """Splits at sentence ends (Arabic and Latin), then commas, so each piece
    stays short enough for the model to read naturally."""
    text = re.sub(r"\s+", " ", text).strip()
    if not text:
        return []
    sentences = [s.strip() for s in re.split(r"(?<=[.!?؟…\n])\s+", text) if s.strip()]
    pieces: list[str] = []
    for sentence in sentences:
        while len(sentence) > limit:
            cut = max(sentence.rfind(mark, 0, limit) for mark in ("،", ",", "؛", ";", " "))
            cut = cut + 1 if cut > limit // 3 else limit
            pieces.append(sentence[:cut].strip())
            sentence = sentence[cut:].strip()
        if sentence:
            pieces.append(sentence)
    merged: list[str] = []
    for piece in pieces:
        if merged and len(merged[-1]) + 1 + len(piece) <= limit:
            merged[-1] = f"{merged[-1]} {piece}"
        else:
            merged.append(piece)
    return merged


def to_wav(samples: np.ndarray, sample_rate: int) -> bytes:
    pcm = (np.clip(samples, -1.0, 1.0) * 32767).astype("<i2")
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(sample_rate)
        out.writeframes(pcm.tobytes())
    return buffer.getvalue()


def host_busy_jiffies() -> tuple[int, int]:
    """(busy, total) CPU time of the whole machine. /proc/stat is not
    namespaced, so inside Docker this still sees every app on the server."""
    with open("/proc/stat") as stat:
        fields = [int(v) for v in stat.readline().split()[1:]]
    idle = fields[3] + (fields[4] if len(fields) > 4 else 0)
    return sum(fields) - idle, sum(fields)


def own_cpu_seconds() -> float:
    times = os.times()
    return times.user + times.system


class LoadGuard:
    """Keeps the voice polite on a server that also runs real apps.

    Every couple of seconds it measures how busy the server's other programs
    are (the whole machine minus this service). When they use more than
    `max_share` of the CPU, or too many replies are already waiting, new
    requests get 503 "busy" and the API tries another server or falls back to
    the phone's own voice. 0 turns the CPU check off (a GPU host).
    """

    def __init__(self, max_share: float, max_waiting: int, interval: float = 2.0,
                 host: Callable[[], tuple[int, int]] = host_busy_jiffies,
                 own: Callable[[], float] = own_cpu_seconds,
                 ticks: int | None = None) -> None:
        self.max_share = max_share
        self.max_waiting = max_waiting
        self.interval = interval
        self.host = host
        self.own = own
        self.ticks = ticks or os.sysconf("SC_CLK_TCK")
        self.others = 0.0
        self.waiting = 0
        self._counter = threading.Lock()
        self._last: tuple[float, tuple[int, int], float] | None = None

    def sample(self, now: float | None = None) -> float:
        """Share of all CPU (0..1) used by everything except this service since the last sample."""
        now = time.monotonic() if now is None else now
        host, own = self.host(), self.own()
        if self._last is not None:
            _, (busy0, total0), own0 = self._last
            total = host[1] - total0
            if total > 0:
                others = (host[0] - busy0) - (own - own0) * self.ticks
                self.others = min(1.0, max(0.0, others / total))
        self._last = (now, host, own)
        return self.others

    def refresh(self) -> None:
        if self.max_share <= 0:
            return
        last = self._last[0] if self._last else None
        if last is None or time.monotonic() - last >= self.interval:
            try:
                self.sample()
            except OSError:
                self.others = 0.0

    def busy(self) -> bool:
        self.refresh()
        return (self.max_share > 0 and self.others > self.max_share) or self.waiting >= self.max_waiting

    def enter(self) -> bool:
        with self._counter:
            if self.busy():
                return False
            self.waiting += 1
            return True

    def leave(self) -> None:
        with self._counter:
            self.waiting = max(0, self.waiting - 1)


def guard_from_env() -> LoadGuard:
    return LoadGuard(float(os.environ.get("VOICE_MAX_OTHERS_SHARE", "0")), int(os.environ.get("VOICE_MAX_WAITING", "4")))


class SpeechRequest(BaseModel):
    text: str = Field(min_length=1, max_length=MAX_CHARACTERS)
    voice: Literal["female", "male"] = "female"
    tone: Literal["warm", "happy", "sad", "calm"] = "warm"


def create_app(engine_factory: Callable[[], Engine] = ChatterboxEngine, token: str | None = None,
               guard: LoadGuard | None = None) -> FastAPI:
    secret = token if token is not None else os.environ.get("VOICE_TOKEN", "")
    if len(secret) < 24:
        raise RuntimeError("VOICE_TOKEN must be set to at least 24 characters.")
    app = FastAPI(title="ChatFlex voice", docs_url=None, redoc_url=None, openapi_url=None)
    guard = guard or guard_from_env()
    lock = threading.Lock()
    state: dict[str, Engine] = {}

    def engine() -> Engine:
        with lock:
            if "engine" not in state:
                state["engine"] = engine_factory()
            return state["engine"]

    def authorized(authorization: str = Header(default="")) -> None:
        supplied = authorization.removeprefix("Bearer ").strip()
        if not hmac.compare_digest(supplied.encode(), secret.encode()):
            raise HTTPException(status_code=401, detail="unauthorized")

    if os.environ.get("VOICE_PRELOAD") == "1":
        engine()

    @app.get("/health")
    def health() -> dict[str, object]:
        return {"ok": True, "busy": guard.busy(), "voices": [v for v in VOICES if (VOICE_DIR / f"{v}.wav").exists()]}

    @app.post("/synthesize", dependencies=[Depends(authorized)])
    def synthesize(request: SpeechRequest) -> Response:
        reference = VOICE_DIR / f"{request.voice}.wav"
        if not reference.exists():
            raise HTTPException(status_code=503, detail="voice_missing")
        pieces = chunks(request.text)
        if not pieces:
            raise HTTPException(status_code=422, detail="empty_text")
        if not guard.enter():
            raise HTTPException(status_code=503, detail="busy", headers={"Retry-After": "5"})
        try:
            tts = engine()
            style = STYLES[request.tone]
            with lock:
                parts: list[np.ndarray] = []
                for piece in pieces:
                    if parts:
                        parts.append(np.zeros(int(tts.sample_rate * PAUSE_SECONDS), dtype=np.float32))
                    parts.append(tts.generate(piece, reference, style))
        finally:
            guard.leave()
        audio = to_wav(np.concatenate(parts), tts.sample_rate)
        return Response(audio, media_type="audio/wav", headers={"Cache-Control": "no-store"})

    return app


if os.environ.get("VOICE_TOKEN"):
    app = create_app()
