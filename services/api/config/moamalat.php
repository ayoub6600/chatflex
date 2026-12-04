<?php

/*
| Moamalat bank-card payments for plans, server-authoritative. ChatFlex shares the merchant
| account and terminal with Otlop (owner's decision), so:
| - merchant references start with CFX and never collide with Otlop's;
| - the gateway's notifications go to Otlop's server (set per terminal), so ChatFlex settles by
|   asking the gateway itself (FilterTransactions) from the app's polling and the reconcile job;
| - ChatFlex has its own token secret, so saved cards never cross between the two apps.
*/
return [
    'merchant_id' => env('MOAMALAT_MERCHANT_ID'),
    'terminal_id' => env('MOAMALAT_TERMINAL_ID'),
    // Hex, as issued by Moamalat (decoded to bytes for the HMAC). Server only.
    'secret_key' => env('MOAMALAT_SECRET_KEY'),
    'token_secret' => env('MOAMALAT_TOKEN_SECRET'),

    'domain' => env('MOAMALAT_DOMAIN', 'https://npg.moamalat.net:6006'),
    'query_base' => env('MOAMALAT_QUERY_BASE', 'https://npg.moamalat.net'),
    'query_timeout' => (int) env('MOAMALAT_QUERY_TIMEOUT', 20),
    'timezone' => env('MOAMALAT_TIMEZONE', 'Africa/Tripoli'),
    'reference_prefix' => 'CFX',

    'page_ttl_minutes' => 30,
    'recheck_seconds' => 6,
    'max_checks' => 200,
    'abandon_after_minutes' => 120,
];
