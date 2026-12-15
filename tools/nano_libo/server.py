"""«نانو ليبو» as a plain HTTP server, for any GPU host (Vast.ai, RunPod, own box).

Same API as serve_modal.py, so ChatFlex only needs CHATFLEX_NANO_LIBO_URL / _KEY:

    POST /draw  {"prompt": "...", "seed": 7, "width": 768, "height": 768, "image": "<base64, optional>"}
    Authorization: Bearer <NANO_LIBO_KEY>
    -> 200 image/jpeg
    GET /health -> {"ok": true}

Run:  NANO_LIBO_KEY=... NANO_LIBO_LORA=<hf repo or empty> uvicorn server:app --host 0.0.0.0 --port 8000
Docker: see Dockerfile next to this file.
"""

import base64
import hmac
import io
import os
import threading

import torch
from diffusers import DiffusionPipeline
from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import Response
from PIL import Image

BASE = os.environ.get("NANO_LIBO_BASE", "black-forest-labs/FLUX.2-klein-4B")

pipe = DiffusionPipeline.from_pretrained(BASE, torch_dtype=torch.bfloat16).to("cuda")
if os.environ.get("NANO_LIBO_LORA"):
    pipe.load_lora_weights(os.environ["NANO_LIBO_LORA"])
lock = threading.Lock()  # one picture at a time per GPU
app = FastAPI()


def clamp(size: int) -> int:
    """Multiples of 16 between 256 and 1024."""
    return max(256, min(1024, size // 16 * 16))


@app.get("/health")
def health():
    return {"ok": True}


@app.post("/draw")
def draw(request: Request, body: dict):
    expected = "Bearer " + os.environ["NANO_LIBO_KEY"]
    if not hmac.compare_digest(request.headers.get("authorization", "").encode(), expected.encode()):
        raise HTTPException(status_code=401)
    args = {
        "prompt": str(body.get("prompt", ""))[:1200],
        "width": clamp(int(body.get("width", 768))),
        "height": clamp(int(body.get("height", 768))),
        "num_inference_steps": 4,
        "generator": torch.Generator("cuda").manual_seed(int(body.get("seed", 0))),
    }
    if body.get("image"):
        args["image"] = [Image.open(io.BytesIO(base64.b64decode(body["image"]))).convert("RGB")]
    with lock:
        picture = pipe(**args).images[0]
    out = io.BytesIO()
    picture.save(out, format="JPEG", quality=90)
    return Response(out.getvalue(), media_type="image/jpeg")
