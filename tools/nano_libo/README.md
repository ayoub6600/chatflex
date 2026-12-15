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

## Training (LoRA)

- Tool: ai-toolkit (ostris) or diffusers' LoRA example, rank 16-32, ~2,000-4,000 steps.
- Hardware: a rented 24 GB GPU (RunPod 4090 ~$0.9/h, 1-3 hours) or Modal; 12 GB is the minimum.
- Check: 50 fixed test prompts (Libyan food, places, clothes, ads) drawn before/after; ship only
  when the owner picks the new pictures as better in a blind side-by-side.
- LoRA weights go to a private Hugging Face repo (`NANO_LIBO_LORA`).

## Serving

`serve_modal.py`: Modal L4 GPU, scales to zero. About 2-4 s per picture warm, so roughly
$0.001-0.002 a picture (`CHATFLEX_NANO_LIBO_COST_USD`), paid from Modal's free $30/month first.
Later it can move to the owner's own GPU box with the same endpoint.

## In ChatFlex (already wired)

- `CHATFLEX_NANO_LIBO_URL` + `CHATFLEX_NANO_LIBO_KEY` set → Nano Libo draws first for everyone.
- Nano Banana (`CHATFLEX_IMAGE_GEMINI=true`, Google billing on) only for plan pictures and the
  owner: first for redrawing a customer's photo, otherwise only when Nano Libo fails.
- Pollinations (free) stays as the last resort.
- Every picture is counted in `image_draws`; the console's «المصاريف والرصيد» card shows
  pictures and cost per service, and DeepSeek's wallet balance with «زيد فلوس / الرصيد كافي».
