"""«نانو ليبو»: ChatFlex's own picture model on a Modal GPU.

FLUX.2 [klein] 4B (Apache-2.0, 4 steps) plus our Libyan LoRA. The ChatFlex server calls it
(CHATFLEX_NANO_LIBO_URL / CHATFLEX_NANO_LIBO_KEY) with JSON and gets the picture bytes back:

    POST {"prompt": "...", "seed": 7, "width": 768, "height": 768, "image": "<base64, optional>"}
    Authorization: Bearer <NANO_LIBO_KEY>
    -> 200 image/jpeg

Deploy (from a Mac with `pip install modal` and `modal token new`):
    modal secret create nano-libo NANO_LIBO_KEY=<long random> HF_TOKEN=<read token>
    NANO_LIBO_LORA=<hf repo of the LoRA, empty for the plain model> modal deploy tools/nano_libo/serve_modal.py

Scales to zero when idle, so an unused day costs nothing (a cold start takes ~20-40 s).
Not yet run on Modal: check it once the Modal card is ready.
"""

from __future__ import annotations

import base64
import io
import os

import modal

BASE = "black-forest-labs/FLUX.2-klein-4B"
LORA = os.environ.get("NANO_LIBO_LORA", "")

image = (
    modal.Image.debian_slim(python_version="3.12")
    .pip_install("torch", "diffusers>=0.36", "transformers", "accelerate", "peft", "sentencepiece", "pillow", "fastapi[standard]")
    .env({"HF_HUB_CACHE": "/cache", "NANO_LIBO_LORA": LORA})
)
cache = modal.Volume.from_name("nano-libo-cache", create_if_missing=True)
app = modal.App("nano-libo", image=image)

with image.imports():
    import fastapi
    import fastapi.responses


@app.cls(gpu="L4", volumes={"/cache": cache}, secrets=[modal.Secret.from_name("nano-libo")], scaledown_window=120, timeout=120)
class NanoLibo:
    @modal.enter()
    def load(self):
        import torch
        from diffusers import DiffusionPipeline

        self.pipe = DiffusionPipeline.from_pretrained(BASE, torch_dtype=torch.bfloat16).to("cuda")
        if os.environ.get("NANO_LIBO_LORA"):
            self.pipe.load_lora_weights(os.environ["NANO_LIBO_LORA"])

    @modal.fastapi_endpoint(method="POST")
    async def draw(self, request: fastapi.Request):
        import hmac

        import torch
        from PIL import Image

        expected = "Bearer " + os.environ["NANO_LIBO_KEY"]
        if not hmac.compare_digest(request.headers.get("authorization", "").encode(), expected.encode()):
            raise fastapi.HTTPException(status_code=401)
        body = await request.json()
        args = {
            "prompt": str(body.get("prompt", ""))[:1200],
            "width": clamp(int(body.get("width", 768))),
            "height": clamp(int(body.get("height", 768))),
            "num_inference_steps": 4,
            "generator": torch.Generator("cuda").manual_seed(int(body.get("seed", 0))),
        }
        if body.get("image"):
            args["image"] = [Image.open(io.BytesIO(base64.b64decode(body["image"]))).convert("RGB")]
        picture = self.pipe(**args).images[0]
        out = io.BytesIO()
        picture.save(out, format="JPEG", quality=90)
        return fastapi.responses.Response(out.getvalue(), media_type="image/jpeg")


def clamp(size: int) -> int:
    """Multiples of 16 between 256 and 1024."""
    return max(256, min(1024, size // 16 * 16))
