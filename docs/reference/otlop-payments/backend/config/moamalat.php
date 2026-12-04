<?php

/*
|--------------------------------------------------------------------------
| Moamalat (Libya) wallet top-up — server-authoritative
|--------------------------------------------------------------------------
| The three secrets are the SAME env vars config/services.php already reads for the old /api/initiate-payment page
| (MOAMALAT_MERCHANT_ID / MOAMALAT_TERMINAL_ID / MOAMALAT_SECRET_KEY). The merchant key is used only on this server:
| to sign the checkout and to query the gateway's own record (FilterTransactions). It never reaches an app or a log.
| Everything else here is non-secret tuning with safe defaults.
*/
return [
    'merchant_id' => env('MOAMALAT_MERCHANT_ID'),
    'terminal_id' => env('MOAMALAT_TERMINAL_ID'),
    // Hex string, as issued by Moamalat (decoded to bytes for the HMAC).
    'secret_key' => env('MOAMALAT_SECRET_KEY'),

    // Where the hosted page loads the gateway's lightbox.js from.
    'domain' => env('MOAMALAT_DOMAIN', 'https://npg.moamalat.net:6006'),
    // Data Service "FilterTransactions" (docs.moamalat.net/filter-api.html): asked server to server before any credit.
    'query_base' => env('MOAMALAT_QUERY_BASE', 'https://npg.moamalat.net'),
    'query_timeout' => (int) env('MOAMALAT_QUERY_TIMEOUT', 20),
    // DateTimeLocalTrxn must be unique per terminal request: requests from this server are serialised (file lock).
    'unique_stamps' => true,

    // Otlop wallets are Libyan dinars.
    'currency' => 'LYD',
    // Amount limits in whole dinars.
    'min_amount' => (float) env('MOAMALAT_MIN_AMOUNT', 5),
    'max_amount' => (float) env('MOAMALAT_MAX_AMOUNT', 1000),
    // 1 LYD = 1000 dirhams (the gateway's minor unit).
    'minor_units' => 1000,
    // Who may top up a wallet by bank card (otlop_users.role).
    'roles' => ['customer'],
    // Card-on-file is switched on per terminal by Moamalat; this only changes what the app tells the customer.
    'card_on_file' => (bool) env('MOAMALAT_CARD_ON_FILE', false),
    // Makes the customer ids sent to the gateway's card vault unguessable. Falls back to APP_KEY. Changing it orphans saved cards.
    'token_secret' => env('MOAMALAT_TOKEN_SECRET'),
    'timezone' => env('MOAMALAT_TIMEZONE', 'Africa/Tripoli'),

    // Lifetime of the signed checkout link.
    'page_ttl_minutes' => 30,
    // The app's status polling asks the gateway at most this often per top-up.
    'recheck_seconds' => 6,
    'max_checks' => 200,
    // A top-up the gateway never saw, with no completed page callback, is closed after this.
    'abandon_after_minutes' => 120,
];
