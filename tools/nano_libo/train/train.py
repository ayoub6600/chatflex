"""Trains one «نانو ليبو» LoRA on a free 16 GB T4 and draws the comparison pictures.

The Kaggle notebook next to this file runs it; it also works on any CUDA box:

    python train.py --data <folder or dataset.zip> --out /kaggle/working

In:  the dataset ChatFlex exports: 00001.jpg + 00001.txt (caption), manifest.json, eval_prompts.txt,
     and current.safetensors when a version is already approved.
Out: nano-libo.safetensors, eval.zip (new/00.jpg…, old/00.jpg…), result.json.

Trains on the undistilled FLUX.2-klein-base-4B with diffusers' own LoRA script (the way our run of
Dec 17 2026 worked), and draws with the fast FLUX.2-klein-4B, the model ChatFlex uses. No token is
needed or read: both models are open (Apache-2.0), and ChatFlex collects the files afterwards.
"""

import argparse
import json
import os
import signal
import subprocess
import sys
import time
import urllib.request
import zipfile
from pathlib import Path

BASE = "black-forest-labs/FLUX.2-klein-base-4B"
FAST = "black-forest-labs/FLUX.2-klein-4B"
DIFFUSERS = "0.43.0"
SCRIPT = f"https://raw.githubusercontent.com/huggingface/diffusers/v{DIFFUSERS}/examples/dreambooth/train_dreambooth_lora_flux2_klein.py"
PICTURES = {".jpg", ".jpeg", ".png", ".webp", ".heic", ".heif"}
# 1,200 cached captions are about 9 GB: they stay in normal memory, and only the batch goes to the GPU.
PATCHES = [
    ("prompt_embeds_cache[idx] = prompt_embeds[i : i + 1]", "prompt_embeds_cache[idx] = prompt_embeds[i : i + 1].cpu()"),
    ("torch.cat([prompt_embeds_cache[idx] for idx in sample_indices], dim=0)",
     "torch.cat([prompt_embeds_cache[idx] for idx in sample_indices], dim=0).to(accelerator.device)"),
]


def prepare(source: Path, folder: Path) -> int:
    """Pictures as RGB JPEGs (long side 1536 at most) with their captions in metadata.jsonl."""
    from PIL import Image, ImageOps

    try:
        from pillow_heif import register_heif_opener

        register_heif_opener()
    except ImportError:
        pass
    folder.mkdir(parents=True, exist_ok=True)
    rows = []
    for path in sorted(p for p in source.rglob("*") if p.suffix.lower() in PICTURES):
        caption = path.with_suffix(".txt")
        text = caption.read_text(encoding="utf-8").strip() if caption.exists() else ""
        if not text:
            continue
        try:
            picture = ImageOps.exif_transpose(Image.open(path)).convert("RGB")
        except Exception as error:  # one unreadable picture must not stop the training
            print("skipped", path.name, type(error).__name__)
            continue
        if min(picture.size) < 384:
            continue
        picture.thumbnail((1536, 1536), Image.LANCZOS)
        picture.save(folder / f"{path.stem}.jpg", quality=95)
        rows.append({"file_name": f"{path.stem}.jpg", "text": text})
    (folder / "metadata.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows), encoding="utf-8")
    return len(rows)


def patched(text: str) -> str:
    for old, new in PATCHES:
        if text.count(old) != 1:
            raise SystemExit(f"The diffusers script changed; cannot patch: {old}")
        text = text.replace(old, new)
    return text


def steps_for(count: int) -> int:
    """About three passes over the pictures, between 800 and 2,500 steps."""
    return max(800, min(2500, count * 3))


def train(data: Path, work: Path, count: int, args) -> tuple[Path, int]:
    script = work / "train_lora.py"
    with urllib.request.urlopen(SCRIPT, timeout=60) as response:
        script.write_text(patched(response.read().decode()), encoding="utf-8")
    quant = work / "quant.json"
    quant.write_text(json.dumps({"load_in_4bit": True, "bnb_4bit_quant_type": "nf4"}))
    steps = args.steps or steps_for(count)
    out = work / "lora"
    command = [
        sys.executable, "-m", "accelerate.commands.launch", "--num_processes=1", "--mixed_precision=bf16", str(script),
        f"--pretrained_model_name_or_path={BASE}", f"--dataset_name={data}", "--image_column=image", "--caption_column=text",
        "--instance_prompt=a photo from Libya", f"--output_dir={out}", f"--bnb_quantization_config_path={quant}",
        "--mixed_precision=bf16", "--gradient_checkpointing", "--cache_latents", "--offload", "--use_8bit_adam", "--optimizer=adamW",
        f"--rank={args.rank}", f"--lora_alpha={args.rank}", f"--resolution={args.resolution}", "--use_aspect_ratio_buckets",
        "--train_batch_size=1", "--gradient_accumulation_steps=1", "--guidance_scale=1", "--caption_dropout=0.05",
        "--learning_rate=1e-4", "--lr_scheduler=constant_with_warmup", "--lr_warmup_steps=100", f"--max_train_steps={steps}",
        "--checkpointing_steps=200", "--checkpoints_total_limit=2", "--skip_final_inference", "--seed=7", "--report_to=tensorboard",
    ]
    process = subprocess.Popen(command, env={**os.environ, "CUDA_VISIBLE_DEVICES": "0"}, start_new_session=True)
    try:
        code = process.wait(timeout=args.hours * 3600)
    except subprocess.TimeoutExpired:
        # Out of time: stop, and use the last checkpoint instead of losing the whole run.
        print("time is up, using the last checkpoint")
        os.killpg(process.pid, signal.SIGTERM)
        try:
            process.wait(timeout=120)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
        code = None
    final = out / "pytorch_lora_weights.safetensors"
    if code == 0 and final.exists():
        return final, steps
    checkpoints = sorted(out.glob("checkpoint-*/pytorch_lora_weights.safetensors"), key=lambda p: int(p.parent.name.split("-")[1]))
    if code is None and checkpoints:
        return checkpoints[-1], int(checkpoints[-1].parent.name.split("-")[1])
    raise SystemExit(f"Training stopped without a result (exit code {code}).")


def compare(new: Path, old: Path | None, prompts: list[str], archive: Path) -> int:
    """The same prompts and seeds with the new version and with what customers have now."""
    import io

    import torch
    from diffusers import Flux2KleinPipeline

    pipe = Flux2KleinPipeline.from_pretrained(FAST, torch_dtype=torch.bfloat16)
    pipe.load_lora_weights(str(new), adapter_name="new")
    if old is not None:
        pipe.load_lora_weights(str(old), adapter_name="old")
    pipe.enable_model_cpu_offload()
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_STORED) as out:
        for side in ("new", "old"):
            if side == "new" or old is not None:
                pipe.enable_lora()
                pipe.set_adapters([side])
            else:
                pipe.disable_lora()
            for index, prompt in enumerate(prompts):
                picture = pipe(prompt=prompt, width=768, height=768, num_inference_steps=4,
                               generator=torch.Generator("cpu").manual_seed(1000 + index)).images[0]
                buffer = io.BytesIO()
                picture.save(buffer, format="JPEG", quality=90)
                out.writestr(f"{side}/{index:02d}.jpg", buffer.getvalue())
    return len(prompts)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", required=True)
    parser.add_argument("--out", default=".")
    parser.add_argument("--work", default="/tmp/nano-libo")
    parser.add_argument("--rank", type=int, default=16)
    parser.add_argument("--resolution", type=int, default=768)
    parser.add_argument("--steps", type=int, default=0, help="0 = from the number of pictures")
    parser.add_argument("--hours", type=float, default=8.5, help="training time limit; Kaggle stops a session at 12 hours")
    args = parser.parse_args()
    started = time.time()
    source, out, work = Path(args.data), Path(args.out), Path(args.work)
    out.mkdir(parents=True, exist_ok=True)
    work.mkdir(parents=True, exist_ok=True)
    if source.is_file():
        with zipfile.ZipFile(source) as packed:
            packed.extractall(work / "raw")
        source = work / "raw"
    count = prepare(source, work / "data")
    print(count, "pictures ready")
    if count < 10:
        raise SystemExit("Too few usable pictures.")
    lora, steps = train(work / "data", work, count, args)
    target = out / "nano-libo.safetensors"
    target.write_bytes(lora.read_bytes())
    prompts = [line.strip() for line in next(source.rglob("eval_prompts.txt")).read_text(encoding="utf-8").splitlines() if line.strip() and not line.startswith("#")]
    current = next(source.rglob("current.safetensors"), None)
    pairs = 0
    try:
        pairs = compare(target, current, prompts, out / "eval.zip")
    except Exception as error:  # the trained file is worth keeping even when the comparison fails
        print("comparison failed:", type(error).__name__, error)
        (out / "eval.zip").unlink(missing_ok=True)
    (out / "result.json").write_text(json.dumps({
        "pictures": count, "steps": steps, "rank": args.rank, "resolution": args.resolution, "base": BASE,
        "learning_rate": 1e-4, "pairs": pairs, "minutes": round((time.time() - started) / 60),
    }))


if __name__ == "__main__":
    main()
