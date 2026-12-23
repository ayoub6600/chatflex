"""Nano Libo LoRA training for a free Kaggle GPU notebook (one 16 GB T4).

The notebook runs this file. It asks the ChatFlex server for its job, downloads the dataset the
owner approved, continues from the last approved LoRA, trains with the diffusers FLUX.2 klein
script, uploads nano-libo-v{N}.safetensors to the PRIVATE Hugging Face repo and tells the server.

No secret is written here. Three values come from the environment (Kaggle secrets):
  NANO_LIBO_API          https://<server>/api/v1/nano-libo/training
  NANO_LIBO_TRAIN_TOKEN  the same value as CHATFLEX_NANO_LIBO_TRAIN_TOKEN on the server
  HF_TOKEN               a Hugging Face token that can write to the private LoRA repo
"""

import hashlib
import json
import os
import subprocess
import sys
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

# The diffusers commit this was written against. The LoRA-resume patch below is tied to its text;
# move it only together with a test run.
DIFFUSERS_REF = "6edb1d812d10133d8f76ffe8c7cd2a823ca63798"
SCRIPT_URL = f"https://raw.githubusercontent.com/huggingface/diffusers/{DIFFUSERS_REF}/examples/dreambooth/train_dreambooth_lora_flux2_klein.py"
WORK = Path(os.environ.get("NANO_LIBO_WORK", "/kaggle/working/nano-libo"))

ADD_ADAPTER = "\n    transformer.add_adapter(transformer_lora_config)\n"
# The same statements the script's own load_model_hook uses, run once right after the fresh
# adapter is added, so training starts from the last approved LoRA instead of from noise.
RESUME_PATCH = ADD_ADAPTER + '''
    if os.environ.get("NANO_LIBO_INIT_LORA"):
        _init = Flux2KleinPipeline.lora_state_dict(os.environ["NANO_LIBO_INIT_LORA"])
        _init = {k.replace("transformer.", ""): v for k, v in _init.items() if k.startswith("transformer.")}
        _init = convert_unet_state_dict_to_peft(_init)
        _bad = set_peft_model_state_dict(transformer, _init, adapter_name="default")
        if getattr(_bad, "unexpected_keys", None):
            raise ValueError(f"The previous LoRA does not fit this model: {_bad.unexpected_keys[:5]}")
        logger.info("Nano Libo: continuing from the previous LoRA")
'''


def env(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        sys.exit(f"{name} is not set (add it as a Kaggle secret and attach it to this notebook)")
    return value


def call(path: str, payload: dict | None = None, to: Path | None = None):
    """One call to the ChatFlex server. The token goes in a header and is never printed."""
    request = urllib.request.Request(
        env("NANO_LIBO_API").rstrip("/") + path,
        data=None if payload is None else json.dumps(payload).encode(),
        headers={"Authorization": "Bearer " + env("NANO_LIBO_TRAIN_TOKEN"), "Accept": "application/json", "Content-Type": "application/json"},
        method="GET" if payload is None else "POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=300) as response:
            body = response.read()
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise RuntimeError(f"The server answered {error.code} for {path}") from None
    if to is not None:
        to.write_bytes(body)
        return to
    return json.loads(body or b"{}").get("data")


def patched(script: str) -> str:
    if script.count(ADD_ADAPTER) != 1:
        raise RuntimeError("The diffusers script changed: the LoRA-resume patch no longer fits. Check DIFFUSERS_REF.")
    return script.replace(ADD_ADAPTER, RESUME_PATCH)


def lora_rank(path: Path) -> int:
    from safetensors import safe_open

    with safe_open(str(path), framework="pt") as file:
        for key in file.keys():
            if "lora_A" in key:
                return int(file.get_slice(key).get_shape()[0])
    raise ValueError("No LoRA weights in " + path.name)


def private_repo(repo: str):
    """The Hugging Face repo, made private if missing. A public repo is refused outright."""
    from huggingface_hub import HfApi

    api = HfApi(token=env("HF_TOKEN"))
    api.create_repo(repo, private=True, exist_ok=True)
    if api.repo_info(repo).private is not True:
        raise RuntimeError(f"{repo} is not private: nothing is uploaded to a public repo")
    return api


def train(job: dict) -> dict:
    WORK.mkdir(parents=True, exist_ok=True)
    data = WORK / "data"
    if call("/dataset", to=WORK / "dataset.zip") is None:
        raise RuntimeError("The server has no dataset for this run")
    with zipfile.ZipFile(WORK / "dataset.zip") as archive:
        archive.extractall(data)
    pictures = [p for p in (data / "train").iterdir() if p.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp"}]
    print(f"Run {job['run']}: nano-libo-v{job['version']} from {len(pictures)} pictures")

    api = private_repo(job["hf_repo"])
    rank = int(job["rank"])
    environment = dict(os.environ)
    if job.get("resume_file"):
        from huggingface_hub import hf_hub_download

        previous = Path(hf_hub_download(job["hf_repo"], job["resume_file"], token=env("HF_TOKEN"), local_dir=WORK / "previous"))
        # A LoRA can only be continued at its own rank.
        rank = lora_rank(previous)
        resume = WORK / "resume"
        resume.mkdir(exist_ok=True)
        (resume / "pytorch_lora_weights.safetensors").write_bytes(previous.read_bytes())
        environment["NANO_LIBO_INIT_LORA"] = str(resume)
        print(f"Continuing from {job['resume_file']} (rank {rank})")

    script = WORK / "train_klein_lora.py"
    with urllib.request.urlopen(SCRIPT_URL, timeout=60) as response:
        script.write_text(patched(response.read().decode()))
    # A 16 GB T4 cannot hold the model in full precision: 4-bit weights, cached latents, text encoder moved off the GPU.
    (WORK / "bnb.json").write_text(json.dumps({"load_in_4bit": True, "bnb_4bit_quant_type": "nf4"}))
    output = WORK / "lora"
    command = [
        "accelerate", "launch", "--mixed_precision=bf16", "--num_processes=1", str(script),
        f"--pretrained_model_name_or_path={job['base_model']}",
        f"--dataset_name={data}", "--image_column=image", "--caption_column=text",
        "--instance_prompt=Libya, photo", f"--output_dir={output}",
        f"--rank={rank}", "--lora_alpha=4", f"--resolution={int(job['resolution'])}",
        "--train_batch_size=1", "--gradient_accumulation_steps=2", "--gradient_checkpointing", "--cache_latents", "--offload",
        f"--bnb_quantization_config_path={WORK / 'bnb.json'}",
        "--guidance_scale=1", "--optimizer=adamW", "--use_8bit_adam", "--learning_rate=1e-4",
        "--lr_scheduler=constant", "--lr_warmup_steps=50", f"--max_train_steps={int(job['steps'])}",
        "--checkpointing_steps=100000", "--skip_final_inference", "--seed=0", "--mixed_precision=bf16", "--report_to=tensorboard",
    ]
    environment["CUDA_VISIBLE_DEVICES"] = "0"
    subprocess.run(command, check=True, env=environment)

    weights = output / "pytorch_lora_weights.safetensors"
    if not weights.exists():
        raise RuntimeError("Training ended without a LoRA file")
    api.upload_file(path_or_fileobj=str(weights), path_in_repo=job["file"], repo_id=job["hf_repo"], commit_message=f"nano-libo-v{job['version']} (run {job['run']})")
    return {"run": job["run"], "steps": int(job["steps"]), "sha256": hashlib.sha256(weights.read_bytes()).hexdigest()}


def main() -> None:
    job = call("/job")
    if job is None:
        print("No training run is waiting. Nothing to do.")
        return
    try:
        result = train(job)
    except BaseException as error:  # the server must hear about a failed run, whatever it was
        call("/failed", {"run": job["run"], "error": f"{type(error).__name__}: {str(error)[:1500]}"})
        raise
    print("Recorded on the server:", call("/done", result))


if __name__ == "__main__":
    main()
