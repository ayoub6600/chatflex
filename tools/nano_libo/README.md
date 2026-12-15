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

## Training (LoRA), free first

- Tool: ai-toolkit (ostris) or diffusers' LoRA example, rank 16-32, ~2,000-4,000 steps.
- **Kaggle (free)**: a notebook with a 16 GB T4 (or P100), about 30 GPU hours a week free. klein 4B
  LoRA needs ~12 GB, so it fits with 8-bit / gradient checkpointing; slower (several hours) but $0.
  Data goes up as a private Kaggle dataset; the LoRA comes back as a file.
- If Kaggle is too slow or out of hours: a rented 24 GB GPU for 1-3 hours (~$1-3 once).
- Check: 50 fixed test prompts (Libyan food, places, clothes, ads) drawn before/after; ship only
  when the owner picks the new pictures as better in a blind side-by-side.
- LoRA weights go to a private Hugging Face repo (`NANO_LIBO_LORA`).

## Serving

Modal is only for serving (answering customers live), not training. `serve_modal.py`: Modal L4 GPU, scales to zero. About 2-4 s per picture warm, so roughly
$0.001-0.002 a picture (`CHATFLEX_NANO_LIBO_COST_USD`), paid from Modal's free $30/month first.
Later it can move to the owner's own GPU box with the same endpoint.

## In ChatFlex (already wired)

- `CHATFLEX_NANO_LIBO_URL` + `CHATFLEX_NANO_LIBO_KEY` set → Nano Libo draws first for everyone.
- Nano Banana (`CHATFLEX_IMAGE_GEMINI=true`, Google billing on) only for plan pictures and the
  owner: first for redrawing a customer's photo, otherwise only when Nano Libo fails.
- Pollinations (free) stays as the last resort.
- Every picture is counted in `image_draws`; the console's «المصاريف والرصيد» card shows
  pictures and cost per service, and DeepSeek's wallet balance with «زيد فلوس / الرصيد كافي».
