"""«نانو ليبو» as a plain HTTP server, for any GPU host (Vast.ai, RunPod, own box).

Same API as serve_modal.py, so ChatFlex only needs CHATFLEX_NANO_LIBO_URL / _KEY:

    POST /draw  {"prompt": "...", "seed": 7, "width": 768, "height": 768, "image": "<base64, optional>",
                 "lora": {"name": "nano-libo-v3", "url": "<signed address>", "scale": 1.0}  (optional)}
    Authorization: Bearer <NANO_LIBO_KEY>
    -> 200 image/jpeg
    POST /upscale {"image": "<base64>", "scale": 2}   (same auth)
    -> 200 image/jpeg, the same picture bigger with real detail (Real-ESRGAN; smooth resize if it can't load)
    GET /health -> {"ok": true}

Run:  NANO_LIBO_KEY=... NANO_LIBO_LORA=<hf repo or empty> uvicorn server:app --host 0.0.0.0 --port 8000
Docker: see Dockerfile next to this file.
"""

import base64
import hmac
import io
import os
import threading
import urllib.request

import numpy as np
import torch
from diffusers import DiffusionPipeline
from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import Response
from PIL import Image

BASE = os.environ.get("NANO_LIBO_BASE", "black-forest-labs/FLUX.2-klein-4B")

pipe = DiffusionPipeline.from_pretrained(BASE, torch_dtype=torch.bfloat16).to("cuda")
if os.environ.get("NANO_LIBO_LORA"):
    pipe.load_lora_weights(os.environ["NANO_LIBO_LORA"])
loaded_lora = None  # name of the version ChatFlex sent last
lock = threading.Lock()  # one picture at a time per GPU
app = FastAPI()

# «حسّن الدقة»: Real-ESRGAN x4plus (BSD-3), loaded on first use through spandrel.
ESRGAN_URL = os.environ.get(
    "NANO_LIBO_UPSCALER",
    "https://github.com/xinntao/Real-ESRGAN/releases/download/v0.1.0/RealESRGAN_x4plus.pth",
)
upscaler = None


def load_upscaler():
    global upscaler
    if upscaler is None:
        from spandrel import ModelLoader  # pip install spandrel

        path = os.path.join(os.environ.get("HF_HOME", "/tmp"), "RealESRGAN_x4plus.pth")
        if not os.path.exists(path):
            torch.hub.download_url_to_file(ESRGAN_URL, path)
        upscaler = ModelLoader().load_from_file(path).cuda().eval().half()
    return upscaler


def checked(request: Request):
    expected = "Bearer " + os.environ["NANO_LIBO_KEY"]
    if not hmac.compare_digest(request.headers.get("authorization", "").encode(), expected.encode()):
        raise HTTPException(status_code=401)


def clamp(size: int) -> int:
    """Multiples of 16 between 256 and 1024."""
    return max(256, min(1024, size // 16 * 16))


def use_lora(lora: dict | None):
    """Loads the approved version ChatFlex names, once; without one the server keeps what it has."""
    global loaded_lora
    name = str((lora or {}).get("name", ""))
    if not name or not name.replace("-", "").isalnum():
        return
    if name != loaded_lora:
        path = os.path.join(os.environ.get("HF_HOME", "/tmp"), name + ".safetensors")
        try:
            if not os.path.exists(path):
                if not str(lora.get("url", "")).startswith("https://"):
                    return
                with urllib.request.urlopen(lora["url"], timeout=60) as source, open(path + ".part", "wb") as out:
                    out.write(source.read())
                os.replace(path + ".part", path)
            pipe.unload_lora_weights()
            loaded_lora = None
            pipe.load_lora_weights(path, adapter_name="libo")
            loaded_lora = name
        except Exception as error:  # a picture without the LoRA is better than no picture
            print("LoRA not loaded:", type(error).__name__)
            return
    pipe.set_adapters(["libo"], [float(lora.get("scale", 1.0))])


@app.get("/health")
def health():
    return {"ok": True}


@app.post("/draw")
def draw(request: Request, body: dict):
    checked(request)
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
        use_lora(body.get("lora"))
        picture = pipe(**args).images[0]
    out = io.BytesIO()
    picture.save(out, format="JPEG", quality=90)
    return Response(out.getvalue(), media_type="image/jpeg")


@app.post("/upscale")
def upscale(request: Request, body: dict):
    checked(request)
    picture = Image.open(io.BytesIO(base64.b64decode(body.get("image", "")))).convert("RGB")
    scale = max(1.0, min(2.0, float(body.get("scale", 2)), 2048 / max(picture.size)))
    size = (round(picture.width * scale), round(picture.height * scale))
    try:
        with lock, torch.inference_mode():
            model = load_upscaler()
            tensor = torch.from_numpy(np.asarray(picture).copy()).permute(2, 0, 1)
            tensor = tensor.unsqueeze(0).half().cuda() / 255
            result = model(tensor).clamp(0, 1)[0].permute(1, 2, 0).float().cpu().numpy()
        big = Image.fromarray((result * 255).round().astype("uint8")).resize(size, Image.LANCZOS)
    except Exception:  # no spandrel, no download, out of memory: a smooth resize is still better than nothing
        torch.cuda.empty_cache()
        big = picture.resize(size, Image.LANCZOS)
    out = io.BytesIO()
    big.save(out, format="JPEG", quality=93)
    return Response(out.getvalue(), media_type="image/jpeg")
