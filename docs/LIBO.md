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

## Other apps (not built yet)

Customer text lives in: Taxista `chats`, `chat_messages`, `complaints`, `reviews`, `request_ratings`;
Otlop `chat_threads`, `chat_messages`, `reviews`; FaceCar (k2l-backend) customer chats, purchase-offer messages, reviews.
Each needs the same read-only scrubbed export, run against a copy of the database, never production, and only after
the owner approves and that app's privacy policy allows it.
