# Libo (ليبو): ChatFlex's own Libyan-dialect model

Libo is a LoRA fine-tune of a small open-weight model (candidates: Qwen3.5 4B/9B, Gemma 4 E4B, both Apache 2.0),
trained on Libyan dialect data the owner teaches. Full plan and costs: see the Libo plan artifact linked from the project thread.

## Data export (step 1)

```
php artisan libo:export                       # owner-authored data only
php artisan libo:export --with-customer-text  # + scrubbed customer questions and rated replies
```

Read-only. Writes JSON Lines to `storage/app/libo/<timestamp>/`:
`sft.jsonl` (chat examples), `preference.jsonl` (👎 reply vs owner's fix), `lexicon.jsonl`, `style.jsonl`,
`rules.jsonl`, `pronunciations.jsonl`, `stats.json`.

Every text passes `App\Domains\Libo\PiiScrubber` (phones, emails, links, long numbers, account names, cue-word addresses).
`--with-customer-text` must stay off until the privacy policy says conversations may be used to improve the service
in anonymized form. The export files contain user-derived text: never commit them, keep them off the public web root,
and delete them after training.

## Customer ratings (👍 / 👎) as training data

Every 👍 / 👎 a customer gives a reply lands in the owner console, Teaching → «تقييمات الزباين». After a 👎 the app
asks (optionally) what the reply should have been; that note is shown to the owner. The owner then:

- approves a 👍 as a good example (optionally editing the reply first),
- writes the right reply for a 👎 and approves it, or
- rejects it (never used).

Only approved rows are training data (`App\Domains\Libo\FeedbackDataset`): an `sft` chat example with the right
reply, and a `preference` pair (chosen = right reply, rejected = what the assistant said) whenever they differ.
A changed rating or note sends the row back to review. Download both files (scrubbed JSONL) from the console
buttons, or with `php artisan libo:export --with-customer-text`.

## Other apps (Taxista, Otlop, FaceCar)

The owner approved (Dec 5 2026) using all text from these apps: rider/driver chats, support chats, complaints,
reviews, ratings, quick replies, store chats, FaceCar customer and purchase-offer chats.

`tools/libo/export_app_text.py --app taxista|otlop|facecar --out DIR` reads one app's MySQL database with SELECTs only,
inside a READ ONLY transaction, scrubs personal data with the same rules as PiiScrubber (plus every user/driver/company
name in that database), and writes `dialogs.jsonl`, `texts.jsonl`, `replies.jsonl`, `stats.json`. No images, audio or
video. Credentials come from DB_* environment variables. Run it on the server against a read-only user or a backup
copy, then copy only the output; never commit the output. Tests: `cd tools/libo && python3 -m unittest`.

GoalMaster (github.com/ayoub6600/goal_master) has no chat tables in the code we can see; its backend is not in the repo.
