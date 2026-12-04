import io
import wave

import numpy as np
from fastapi.testclient import TestClient

import voice_service
from voice_service import STYLES, chunks, create_app

TOKEN = "t" * 32


class FakeEngine:
    sample_rate = 24000

    def __init__(self):
        self.calls = []

    def generate(self, text, reference, style):
        self.calls.append((text, reference.name, style))
        return np.full(2400, 0.1, dtype=np.float32)


def client(tmp_path, monkeypatch, engine):
    (tmp_path / "female.wav").write_bytes(b"RIFF")
    monkeypatch.setattr(voice_service, "VOICE_DIR", tmp_path)
    return TestClient(create_app(lambda: engine, token=TOKEN))


def test_requires_the_shared_token(tmp_path, monkeypatch):
    engine = FakeEngine()
    api = client(tmp_path, monkeypatch, engine)
    assert api.post("/synthesize", json={"text": "أهلا"}).status_code == 401
    assert api.post("/synthesize", json={"text": "أهلا"}, headers={"Authorization": "Bearer wrong"}).status_code == 401
    assert engine.calls == []


def test_returns_wav_with_the_tone_style(tmp_path, monkeypatch):
    engine = FakeEngine()
    api = client(tmp_path, monkeypatch, engine)
    response = api.post(
        "/synthesize",
        json={"text": "أهلا! كيف حالك؟", "voice": "female", "tone": "happy"},
        headers={"Authorization": f"Bearer {TOKEN}"},
    )
    assert response.status_code == 200
    assert response.headers["content-type"] == "audio/wav"
    with wave.open(io.BytesIO(response.content)) as audio:
        assert audio.getframerate() == 24000
        assert audio.getsampwidth() == 2
    assert engine.calls == [("أهلا! كيف حالك؟", "female.wav", STYLES["happy"])]


def test_missing_voice_and_bad_input_are_refused(tmp_path, monkeypatch):
    api = client(tmp_path, monkeypatch, FakeEngine())
    auth = {"Authorization": f"Bearer {TOKEN}"}
    assert api.post("/synthesize", json={"text": "أهلا", "voice": "male"}, headers=auth).status_code == 503
    assert api.post("/synthesize", json={"text": "أهلا", "tone": "angry"}, headers=auth).status_code == 422
    assert api.post("/synthesize", json={"text": "x" * 1601}, headers=auth).status_code == 422


def test_long_text_is_split_at_sentence_ends():
    text = "جملة أولى قصيرة. " + ("كلمة " * 80) + "؟ وأخيرا!"
    pieces = chunks(text, limit=120)
    assert all(len(piece) <= 120 for piece in pieces)
    assert " ".join(pieces).replace("  ", " ") == " ".join(text.split())
    assert chunks("  ") == []
    assert chunks("أهلا. كيف حالك؟") == ["أهلا. كيف حالك؟"]


def test_refuses_new_work_when_the_servers_other_apps_are_busy(tmp_path, monkeypatch):
    host = {"busy": 0, "total": 0}
    guard = voice_service.LoadGuard(0.5, 4, interval=0, host=lambda: (host["busy"], host["total"]), own=lambda: 0.0, ticks=100)
    guard.sample(now=0)
    engine = FakeEngine()
    (tmp_path / "female.wav").write_bytes(b"RIFF")
    monkeypatch.setattr(voice_service, "VOICE_DIR", tmp_path)
    api = TestClient(create_app(lambda: engine, token=TOKEN, guard=guard))
    auth = {"Authorization": f"Bearer {TOKEN}"}

    host.update(busy=80, total=100)  # other apps use 80% of the CPU
    response = api.post("/synthesize", json={"text": "أهلا"}, headers=auth)
    assert response.status_code == 503 and response.json()["detail"] == "busy"
    assert response.headers["retry-after"] == "5"
    assert api.get("/health").json()["busy"] is True
    assert engine.calls == []

    host.update(busy=100, total=200)  # 20% since the last sample
    assert api.post("/synthesize", json={"text": "أهلا"}, headers=auth).status_code == 200


def test_own_cpu_time_is_not_counted_against_the_server():
    host = {"busy": 0, "total": 0}
    own = {"seconds": 0.0}
    guard = voice_service.LoadGuard(0.5, 4, interval=0, host=lambda: (host["busy"], host["total"]), own=lambda: own["seconds"], ticks=100)
    guard.sample(now=0)
    host.update(busy=90, total=100)
    own["seconds"] = 0.8  # 80 of the 90 busy ticks were the voice itself
    assert round(guard.sample(now=1), 2) == 0.10
    assert guard.busy() is False


def test_too_many_waiting_replies_are_refused():
    guard = voice_service.LoadGuard(0, 2)
    assert guard.enter() and guard.enter()
    assert guard.enter() is False
    guard.leave()
    assert guard.enter() is True
