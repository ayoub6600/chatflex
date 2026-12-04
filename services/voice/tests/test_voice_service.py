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
