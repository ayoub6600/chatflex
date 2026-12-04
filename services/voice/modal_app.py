"""Runs the ChatFlex voice on a Modal GPU, billed per second and idle (free)
when nobody is talking.

    pip install modal && modal setup
    modal secret create chatflex-voice VOICE_TOKEN=<a long random token>
    modal deploy modal_app.py

Put the printed https URL in the API's CHATFLEX_VOICE_URL and the same token in
CHATFLEX_VOICE_TOKEN.
"""

import modal

image = (
    modal.Image.debian_slim(python_version="3.12")
    .apt_install("ffmpeg", "libsndfile1")
    .pip_install_from_requirements("requirements.txt")
    .env({"VOICE_DIR": "/root/voices", "HF_HOME": "/cache", "VOICE_PRELOAD": "1"})
    .add_local_dir("voices", "/root/voices")
    .add_local_python_source("voice_service")
)

app = modal.App("chatflex-voice")
weights = modal.Volume.from_name("chatflex-voice-weights", create_if_missing=True)


@app.function(
    image=image,
    gpu="L4",
    secrets=[modal.Secret.from_name("chatflex-voice")],
    volumes={"/cache": weights},
    # Stay warm 5 minutes after the last reply so a conversation never waits
    # for a cold start between turns, then scale to zero.
    scaledown_window=300,
    timeout=600,
    max_containers=1,
)
@modal.concurrent(max_inputs=4)
@modal.asgi_app()
def web():
    from voice_service import create_app

    return create_app()
