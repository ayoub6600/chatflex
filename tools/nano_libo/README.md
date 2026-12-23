# «نانو ليبو» (Nano Libo): ChatFlex's own picture model

Owner's goal (Dec 15 2026): our own image model that draws Libyan things really well, free for
customers, with Google's Nano Banana kept as a pay-per-picture fallback for paid plans.

## Base model

**FLUX.2 [klein] 4B** (`black-forest-labs/FLUX.2-klein-4B`, Apache-2.0: free commercial use and
self-hosting). Draws in 4 steps, also edits from a reference photo (used for «حوّل صورتي»).
Training uses the undistilled `FLUX.2-klein-base-4B`; the LoRA then loads on the fast model.
Not chosen: klein 9B (non-commercial licence), Qwen-Image 20B (too big for cheap serving),
FLUX.1 schnell (older, weaker text and editing). Z-Image Turbo 6B (Apache-2.0) is the backup.

## Data (Libyan pictures)

Target 1,500-3,000 pictures, each with an English caption that names the Libyan thing
(`bazeen`, `Libyan red tea with foam`, `jard wrap`, `Tripoli medina`, `Ghadames`...).

1. Owner's and staff's own photos (food, streets, shops, clothes, Libyan ads): best source, we own them.
2. Shops in ChatFlex that opt in (shop assistant product photos), only with their consent.
3. Openly licensed pictures (Wikimedia Commons CC-BY/CC0, Openverse) with the licence kept in a CSV.
Never: pictures scraped from Facebook/Instagram, customers' private chat photos, faces of people
who did not agree.

Captions: written by a vision model, then the Libyan word list in `ImageMaker::LIBYAN` is used
so the same words mean the same thing everywhere.

## Owner uploads

Console → «صور نانو ليبو»: the owner picks pictures on the phone (gallery or camera), chooses the
kind (food, places, clothing, ads) and who took them («أنا صوّرتها» / «واحد ثاني وموافق»).
Files: `storage/app/nano-libo/<kind>/` on the server, rows in `nano_libo_photos` (consent + note).
For training they are copied to the Mac (scp via Mac Remote Control) next to the open-licence set
in `~/Code/nano-libo-data/`.

## Training pipeline: Libo gets better from use

```
customer turns on «ساعد ليبو يتعلّم من صوري»  →  pictures Libo draws are kept (nano_libo_samples, pending)
→ owner reviews them in the console  →  nano-libo:export-dataset (zip + manifest, duplicates removed)
→ nano-libo:train (200 new pictures and 14 days, or «درّب توا»)  →  Kaggle notebook trains, continuing from the approved LoRA
→ nano-libo-v{N}.safetensors in the PRIVATE Hugging Face repo  →  nano_libo_versions (candidate)
→ blind test in the console (50 fixed prompts, old next to new)  →  approved only if the owner picked it
```

### 0. The first LoRA (run 2, Dec 17 2026)

`~/Code/nano-libo-data/lora-run2/nano-libo-lora-run2.safetensors`: diffusers/PEFT format, 120 tensors,
rank 16 (alpha 4), bf16, 33 MB, 2,500 steps on **`FLUX.2-klein-base-4B`** (the undistilled base, not
the distilled model), trained with diffusers' `train_dreambooth_lora_flux2_klein.py`. It loads on the
distilled 4-step model for drawing. Upload it as version 1 and record it:

```bash
export CHATFLEX_NANO_LIBO_HF_REPO=<user>/<repo>     # private
export CHATFLEX_HF_TOKEN=...                        # in the shell only, never in a file here
python tools/nano_libo/upload_lora.py ~/Code/nano-libo-data/lora-run2/nano-libo-lora-run2.safetensors --version 1
php artisan nano-libo:register-version 1 --steps=2500 --rank=16     # on the server
```

`upload_lora.py` creates the repo private when missing and **refuses to upload when the repo is
public**. Version 1 is a candidate like any other: it serves customers only after the blind test.

### 1. Consent (explicit, off by default)

- App → «ذاكرتي» → «ساعد ليبو يتعلّم من صوري». Turning it on shows what is kept and what never is,
  and needs «موافق، وعمري 18 سنة أو أكثر». Stored as `users.train_consent_at`.
- Turning it off **deletes** every kept picture of that customer (rows and files). So does deleting the account.
- Never kept: visitors (they have no account and cannot draw); likely minors (anyone studying a school
  stage in «وضع الدراسة», who also cannot turn it on); anything made from a photo the customer sent or
  from an earlier picture (`src`/`act` jobs: personal photos, real faces); prompts about a real person;
  ads; a picture the content check refused (it is never stored); a reply with 👎 or a report; pictures
  drawn by Nano Banana (Google's terms do not allow training on them).
- Captions are the English drawing description passed through `PiiScrubber` (names, phones, emails, links removed).
- There is no automatic face detector on the server: the owner's review is the last check, with «فيها وجه حقيقي» as a reject reason.

### 2. Review and dataset

Console → «صور نانو ليبو» → review card: approve / reject (reject deletes the file). The owner sees
the picture and caption, never whose it is.

```bash
php artisan nano-libo:export-dataset            # new approved pictures → storage/app/.../nano-libo/exports/<date>/dataset.zip + manifest.json
php artisan nano-libo:export-dataset --all      # every approved picture
```

The zip is a Hugging Face «imagefolder» (`train/<sha256>.<ext>` + `train/metadata.jsonl`). Exact copies
(sha256) and near copies (8x8 fingerprint) are taken once. No account data is in it.

### 3. Training (free, Kaggle)

`php artisan nano-libo:train` runs daily from the scheduler: it queues a run when 200 new approved
pictures came in **and** 14 days passed since the last version (`--force`, or «درّب توا» in the console, skips the wait).

One-time setup on Kaggle (free account, GPU T4, Internet on):
1. New notebook named `nano-libo-train`, import `tools/nano_libo/kaggle/nano_libo_train.ipynb`, keep it **private**.
2. Add-ons → Secrets, attach three: `NANO_LIBO_API` (`https://<server>/api/v1/nano-libo/training`),
   `NANO_LIBO_TRAIN_TOKEN` (= `CHATFLEX_NANO_LIBO_TRAIN_TOKEN` on the server), `HF_TOKEN` (write access to the private repo).
3. When the console says a run is waiting: «Save & Run All». With no run waiting the notebook stops in seconds,
   so it can also be put on Kaggle's own schedule.

The notebook downloads `kaggle/train.py` from the server and runs it: job → dataset → previous approved
LoRA from Hugging Face → diffusers script (pinned commit, patched to start from the previous LoRA) with
4-bit weights, cached latents, offloaded text encoder, 512 px, rank 16 → upload `nano-libo-v{N}.safetensors`
(refused if the repo is public) → report to the server. No secret is in the notebook or in this repo.

`CHATFLEX_KAGGLE_USERNAME` / `CHATFLEX_KAGGLE_KEY` (optional) let the server push the notebook itself to start
a run. Kaggle does not attach secrets through its API, so check the first such run; if the secrets are
missing, open the notebook and run it by hand.

Not yet proven on real hardware: that klein 4B LoRA training fits a 16 GB T4 with these settings. The
first Kaggle run is the test; a failed run is recorded in the console with its error. Fallback: a rented
24 GB GPU with `~/Code/nano-libo-data/lora-run2/train_vast_base.sh` (what made run 2).

fal's trainer: `CHATFLEX_NANO_LIBO_FAL_TRAINER=false`. fal withdrew its klein 4B trainer (its 9B one makes
LoRAs the 4B model cannot load), so turning it on only stops runs with `fal_trainer_unavailable`.

### 4-5. Versions and the blind test

`nano_libo_versions`: `candidate` → `approved` (one at a time) → `retired`. Console → versions →
«ابدا التقييم الأعمى» draws the 50 prompts of `services/api/resources/nano_libo/eval_prompts.txt` with the
same seed by the approved version (or the plain model when none) and by the candidate, on fal (100
pictures, about $1). The owner sees A/B in random order and taps the better one; the score stays hidden
until all 50 are answered. «اعتمدها» works only when the owner picked the new pictures more often.

### 6. Drawing with the LoRA

Cloudflare's picture models take no LoRA, so the approved LoRA draws on fal
(`fal-ai/flux-2/klein/4b/lora`, `loras: [{path, scale}]`, $0.01 per megapixel) as `nano_libo_fal`,
up to `CHATFLEX_NANO_LIBO_FAL_DAILY_USD` (0.5) a day.

fal's hosted models cannot read a private Hugging Face repo (no token field, authenticated URLs refused).
The repo stays private: the server reads the file with `CHATFLEX_HF_TOKEN` and copies it to fal's storage;
fal loads it from that link. The link is long and random but not access-controlled, expires after 7 days
and is made again; it is kept in the database only.

## Serving

Modal refused all of the owner's cards (Dec 15), so serving runs on a host paid in crypto (USDT):

| Host | Pay with | GPU price | ~Cost per picture* |
|---|---|---|---|
| **Vast.ai** (recommended) | crypto via BitPay / Crypto.com, or card | RTX 3090/4090 ~$0.15-0.40/h, per second | ~$0.0003 |
| RunPod Serverless | crypto (KYC first), card; $10 minimum | L4/3090 24 GB $0.75/h, per second | ~$0.0007 |
| Modal | card only (refused) | L4 ~$0.80/h | ~$0.0007 |

*About 3 s of GPU per 768 px picture warm. Cold starts (model load, ~20-40 s) also bill.
Free GPU hosting (HF ZeroGPU) needs a paid HF Pro card subscription, so it is out.

`server.py` + `Dockerfile`: the same `/draw` API for any GPU host (Vast, RunPod pod, own box).
`serve_modal.py` stays for Modal if a card ever works there.

## In ChatFlex (already wired)

Order for every picture: `nano_libo` (our GPU) → `nano_libo_fal` (approved LoRA on fal) → `cloudflare`
(Workers AI, free to its daily limit) → `gemini` (Nano Banana, paid pictures only) → `pollinations`.
A hard paid picture (a customer's photo, people, writing) goes to `gemini` first.

- `CHATFLEX_NANO_LIBO_URL` + `CHATFLEX_NANO_LIBO_KEY`: our own GPU server (`server.py`).
- `CHATFLEX_NANO_LIBO_HF_REPO`, `CHATFLEX_HF_TOKEN`, `CHATFLEX_FAL_KEY`, `CHATFLEX_NANO_LIBO_FAL_DAILY_USD`,
  `CHATFLEX_NANO_LIBO_TRAIN_TOKEN`: the pipeline above (all empty in `.env.example`).
- Every picture is counted in `image_draws`; the console's «المصاريف والرصيد» card shows pictures and
  cost per service (blind-test pictures apart), today's Cloudflare count and today's fal spend.
