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
They enter training as approved. Customers' pictures enter only with their consent, and wait for
the owner's yes on the same page.

## Training by itself

```
owner uploads ─┐
customers who ─┴─> nano_libo_samples ──approved──> Kaggle (free T4) ──> candidate version
agreed (reviewed)                                                         │ blind choice in the console
                              private Hugging Face repo <─────────────────┤
                              drawing for customers <── approved ─────────┘
```

`php artisan nano-libo:train` runs every five minutes from the scheduler and moves one run a step at
a time: export, upload, notebook, download, Hugging Face. It starts by itself when there are 200 new
approved pictures and 14 days since the last training, and stops after 3 failures in a row.

### 1. Prepare Kaggle (free, once)

1. Make an account on kaggle.com and **verify the phone number** (Settings > Phone verification).
   Without it Kaggle gives no GPU and no internet to notebooks.
2. Settings > API > create a token. Put the username and key in the server's `.env`:
   `CHATFLEX_KAGGLE_USERNAME`, `CHATFLEX_KAGGLE_KEY`.

Kaggle Secrets are **not needed**: the notebook holds and reads no token. ChatFlex collects the
trained file from Kaggle and uploads it to Hugging Face itself.

### 2. Prepare Hugging Face (free, once)

1. Make an account on huggingface.co, then Settings > Access Tokens > a token with **write** access.
2. In `.env`: `CHATFLEX_HF_TOKEN`, and `CHATFLEX_NANO_LIBO_HF_REPO` as `account/nano-libo`.
   ChatFlex creates the repo as private. If the repo is public, it uploads nothing.

Run `php artisan config:cache` after changing `.env`.

### 3. The first training

1. Console > «صور نانو ليبو»: upload pictures (at least 20; 300+ to see a difference; 1,000+ is the
   real goal) and approve the ones waiting.
2. Press «درّب توا (مجاني)», or on the server `php artisan nano-libo:train --now`.
3. Follow it on the same page. It takes hours. Kaggle gives about 30 GPU hours a week.

`php artisan nano-libo:export-dataset` only makes the zip (pictures, captions, `manifest.json`), for
looking at it or training elsewhere. Delete it afterwards.

### 4. Approving a version

Every new version draws the 50 prompts in `eval_prompts.txt`, and so does the version in use (or the
plain model). Console > «النسخ» > «قارن» shows them side by side as «أ» and «ب» without saying which is
new. Only when the owner picks the new side does it become approved and draw for customers.

### Drawing with the approved version

- `CHATFLEX_FAL_KEY` set: provider `nano_libo_fal`, about $0.01 per 1024 px picture, up to
  `CHATFLEX_NANO_LIBO_FAL_DAILY_USD` a day (0.5). fal cannot read a private Hugging Face repo, so it
  gets the file from ChatFlex by a signed address that expires. The repo stays private.
- `CHATFLEX_NANO_LIBO_URL` set (our own GPU): `server.py` downloads and loads the approved version.

### Paid training on fal: not available

fal lists no FLUX.2 klein 4B trainer any more (checked Dec 23 2026), and a LoRA from its 9B trainer does
not load on our 4B model. `CHATFLEX_NANO_LIBO_TRAIN_FAL` spends nothing; the console only says why.

### Using a LoRA we already have (run 2, Dec 17 2026)

Copy `nano-libo-lora-run2.safetensors` from the Mac to the server, then:

```bash
php artisan nano-libo:add-version /path/nano-libo-lora-run2.safetensors --photos=621 --steps=2500 --rank=16
```

It is uploaded to the private repo and becomes a candidate. It has no comparison pictures, so the
console offers to draw them on fal (100 pictures, about $0.59, shown before you agree).

### Which model the LoRA is trained on

`FLUX.2-klein-base-4B` (undistilled), as Black Forest Labs advises; the file then loads on the fast
`FLUX.2-klein-4B`, which `fal-ai/flux-2/klein/4b/lora` and `server.py` use. `train/train.py` uses
diffusers' own klein LoRA script at a pinned version: rank 16, 768 px, 4-bit base, 8-bit Adam and
gradient checkpointing, to fit 16 GB. After 8.5 hours it stops and keeps the last checkpoint.
**Not yet run on a real Kaggle T4**: if it runs out of memory, lower `--resolution` to 512.

### Privacy rules in the code

Never collected: guests, accounts without consent, accounts known to be under 18, anything made from
a customer's photo, clear faces, reported replies, suspended accounts, pictures not checked by `ContentSafety`, 👎, and pictures drawn by
Gemini (Google's terms). Withdrawing deletes the rows, the files and any export;
rejecting deletes the file. Every version trains from the start on the pictures allowed that day, not
on top of the last version, so what was withdrawn is really out of the next one. The Kaggle dataset
is emptied after every run. A version that is already trained cannot forget a picture.

### Rented GPUs

Never leave a **stopped** Vast.ai instance: its disk is billed every day (Dec 2026: about $2.27 a day
for three stopped ones). Delete it when the work is done.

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

- `CHATFLEX_NANO_LIBO_URL` + `CHATFLEX_NANO_LIBO_KEY` set → Nano Libo draws first for everyone.
- Nano Banana (`CHATFLEX_IMAGE_GEMINI=true`, Google billing on) only for plan pictures and the
  owner: first for redrawing a customer's photo, otherwise only when Nano Libo fails.
- Pollinations (free) stays as the last resort.
- Every picture is counted in `image_draws`; the console's «المصاريف والرصيد» card shows
  pictures and cost per service, and DeepSeek's wallet balance with «زيد فلوس / الرصيد كافي».
