"""Upload a trained Nano Libo LoRA to the PRIVATE Hugging Face repo as nano-libo-v{N}.safetensors.

    export CHATFLEX_NANO_LIBO_HF_REPO=<user>/<repo>
    export CHATFLEX_HF_TOKEN=...            # a token that can write to that repo; never put it in a file here
    python tools/nano_libo/upload_lora.py ~/Code/nano-libo-data/lora-run2/nano-libo-lora-run2.safetensors --version 1

It refuses to upload when the repo is public (or when Hugging Face does not say it is private),
and it never prints the token. Then record the version on the server:

    php artisan nano-libo:register-version 1 --steps=2500 --rank=16
"""

import argparse
import hashlib
import json
import os
import struct
import sys
from pathlib import Path


def inspect(path: Path) -> dict:
    """Reads the safetensors header only: LoRA rank, tensor count and what it was trained with."""
    with path.open("rb") as file:
        size = struct.unpack("<Q", file.read(8))[0]
        if size <= 0 or size > 100_000_000:
            raise ValueError("not a safetensors file")
        header = json.loads(file.read(size))
    header.pop("__metadata__", None)
    ranks = sorted({value["shape"][0] for key, value in header.items() if "lora_A" in key or "lora_down" in key})
    if not ranks:
        raise ValueError("no LoRA weights in this file")
    return {"tensors": len(header), "ranks": ranks, "diffusers_format": all(key.startswith("transformer.") for key in header)}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("file", type=Path, help="the trained .safetensors LoRA")
    parser.add_argument("--version", type=int, default=1, help="N in nano-libo-v{N}.safetensors (default 1)")
    parser.add_argument("--replace", action="store_true", help="overwrite the file if this version is already in the repo")
    parser.add_argument("--dry-run", action="store_true", help="check the file and the repo, upload nothing")
    arguments = parser.parse_args()

    repo = os.environ.get("CHATFLEX_NANO_LIBO_HF_REPO", "").strip()
    token = os.environ.get("CHATFLEX_HF_TOKEN", "").strip()
    if not repo or not token:
        print("Set CHATFLEX_NANO_LIBO_HF_REPO and CHATFLEX_HF_TOKEN in the environment first.", file=sys.stderr)
        return 2
    if arguments.version < 1 or not arguments.file.is_file():
        print("Give an existing .safetensors file and a version of 1 or more.", file=sys.stderr)
        return 2

    details = inspect(arguments.file)
    name = f"nano-libo-v{arguments.version}.safetensors"
    digest = hashlib.sha256(arguments.file.read_bytes()).hexdigest()
    print(f"{arguments.file.name}: {details['tensors']} tensors, rank {details['ranks']}, sha256 {digest}")
    if not details["diffusers_format"]:
        print("Warning: not in diffusers format (keys do not start with 'transformer.'); fal and the trainer expect that format.", file=sys.stderr)

    from huggingface_hub import HfApi

    api = HfApi(token=token)
    api.create_repo(repo, private=True, exist_ok=True)
    # create_repo does not change an existing repo: ask what it really is, and take only a clear "private".
    if api.repo_info(repo).private is not True:
        print(f"Refused: {repo} is public (or its visibility is unknown). Make it private first.", file=sys.stderr)
        return 1
    if api.file_exists(repo, name) and not arguments.replace:
        print(f"Refused: {name} is already in {repo}. Use the next version number, or --replace.", file=sys.stderr)
        return 1
    if arguments.dry_run:
        print(f"Dry run: would upload to {repo}/{name}")
        return 0
    api.upload_file(path_or_fileobj=str(arguments.file), path_in_repo=name, repo_id=repo, commit_message=f"Add {name}")
    print(f"Uploaded {repo}/{name} (private).")
    print(f"Next: php artisan nano-libo:register-version {arguments.version} --rank={details['ranks'][0]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
