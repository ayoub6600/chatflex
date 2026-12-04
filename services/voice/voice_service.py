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


class SpeechRequest(BaseModel):
    text: str = Field(min_length=1, max_length=MAX_CHARACTERS)
    voice: Literal["female", "male"] = "female"
    tone: Literal["warm", "happy", "sad", "calm"] = "warm"


def create_app(engine_factory: Callable[[], Engine] = ChatterboxEngine, token: str | None = None) -> FastAPI:
    secret = token if token is not None else os.environ.get("VOICE_TOKEN", "")
    if len(secret) < 24:
        raise RuntimeError("VOICE_TOKEN must be set to at least 24 characters.")
    app = FastAPI(title="ChatFlex voice", docs_url=None, redoc_url=None, openapi_url=None)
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
        return {"ok": True, "voices": [v for v in VOICES if (VOICE_DIR / f"{v}.wav").exists()]}

    @app.post("/synthesize", dependencies=[Depends(authorized)])
    def synthesize(request: SpeechRequest) -> Response:
        reference = VOICE_DIR / f"{request.voice}.wav"
        if not reference.exists():
            raise HTTPException(status_code=503, detail="voice_missing")
        pieces = chunks(request.text)
        if not pieces:
            raise HTTPException(status_code=422, detail="empty_text")
        tts = engine()
        style = STYLES[request.tone]
        with lock:
            parts: list[np.ndarray] = []
            for piece in pieces:
                if parts:
                    parts.append(np.zeros(int(tts.sample_rate * PAUSE_SECONDS), dtype=np.float32))
                parts.append(tts.generate(piece, reference, style))
        audio = to_wav(np.concatenate(parts), tts.sample_rate)
        return Response(audio, media_type="audio/wav", headers={"Cache-Control": "no-store"})

    return app


if os.environ.get("VOICE_TOKEN"):
    app = create_app()
