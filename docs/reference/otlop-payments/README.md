# Otlop wallet top-up code (reference for ChatFlex)

These files are copied read-only from the Otlop repos on the owner's Mac. They are a reference for building
ChatFlex's own wallet top-up, not code that ChatFlex runs. The owner asked ChatFlex to use the same Moamalat
merchant account as Otlop, plus the same "LYPay" (bank transfer) top-up.

- Backend: `backend/`, from the Otlop backend `worktrees/unified-backend` at commit `8e64c86` (Laravel).
  `routes-excerpt.txt` and `config-services-excerpt.txt` are excerpts (`file:line`), not whole files.
- App: `flutter/payments/`, from the Otlop customer app `worktrees/unified-customer` at commit `c5e2a7a`.

The copies contain no secret values. Otlop reads every key from `.env`, and the files hold only the
variable names. Moamalat's comments say this flow was ported from the Taxista backend.

## Moamalat (bank card), server-authoritative

The app never decides that money arrived. Only the gateway's own record credits a wallet.

1. **Start**: `POST /api/payment/moamalat/initiate {amount}` (signed in) creates a `wallet_topups` row with a unique
   `merchant_reference`. The amount is fixed by the server, in dirhams (1 LYD = 1000). The limits are
   `MOAMALAT_MIN_AMOUNT` and `MOAMALAT_MAX_AMOUNT`. The response includes a **signed, 30-minute link** to our own page.
   `GET /api/payment/moamalat/options` tells the app whether card top-up is offered.
2. **Hosted page** (`MoamalatCheckoutController::show` → `resources/views/payments/moamalat_topup.blade.php`):
   this is our page, opened in a WebView. It loads the gateway's **Lightbox** (`{MOAMALAT_DOMAIN}/js/lightbox.js`,
   default `https://npg.moamalat.net:6006`) with `MID`, `TID`, `AmountTrxn`, `MerchantReference`, `TrxDateTime`,
   `SecureHash`, plus `TokenCustomerId`/`TokenCustomerSession` for the gateway's saved-card vault.
   The page is the only place the checkout is signed.
3. **SecureHash**: HMAC-SHA256 over the fields sorted by key and joined as `k=v&k=v`. The HMAC key is
   `hex2bin(MOAMALAT_SECRET_KEY)`, and the result is uppercase hex (`MoamalatTopUpService::sign()` / `canonical()`).
   - Checkout signs: `Amount, DateTimeLocalTrxn (YmdHis, Africa/Tripoli), MerchantId, MerchantReference, TerminalId`.
   - Query (FilterTransactions) signs: `DateTimeLocalTrxn, MerchantId, TerminalId`.
   - Notification is verified over: `Amount, Currency, DateTimeLocalTrxn, MerchantId, TerminalId`, plus a MID/TID match.
4. **Page callbacks** (`POST /api/payments/moamalat/topups/{id}/complete|failed|cancel`, signed URLs): the page relays
   what Lightbox said. This is stored as evidence only and **triggers a check**. It never credits.
5. **Gateway notification** (`POST /api/payments/moamalat/notify`, server to server, HMAC-verified as above): it
   also only triggers a check. **The notification URL is set per terminal in the Moamalat portal**, so a terminal
   shared with Otlop sends its notifications to Otlop's server, not ChatFlex's.
6. **Verify** (`MoamalatTopUpService::verify()` + `MoamalatGateway::transactionsFor()`): ask the gateway's Data
   Service `POST {MOAMALAT_QUERY_BASE}/cube/paylink.svc/api/FilterTransactions` by `MerchantReference`.
   Only an **approved sale for exactly this reference, amount and currency (LYD / 434)** credits the wallet:
   one ledger posting, once, under the row lock.
7. **Status and reconcile**: the app polls `GET /api/payment/moamalat/{topup}/status`, which re-asks the gateway at
   most every 6 s. The `moamalat:reconcile` job (every 2 min) settles approved top-ups that nobody finished, and
   closes abandoned ones after 120 min.

### Sharing one merchant account with Otlop: what ChatFlex must handle

- **Merchant reference**: give it a ChatFlex prefix (for example `CFX-…`) so it never clashes with Otlop's.
  Verify must match on the exact reference.
- **Notifications** reach Otlop only (step 5). ChatFlex must rely on **polling plus the reconcile job**
  (FilterTransactions), which this design already supports. Otlop's notify handler ignores references it doesn't know.
- **`DateTimeLocalTrxn` must be unique per terminal request.** Otlop serialises its own requests with a file lock,
  but two servers share the terminal. Use a clearly different second, or retry on a duplicate-stamp error.
- **Saved cards**: `TokenCustomerId` is an HMAC with `MOAMALAT_TOKEN_SECRET`. Give ChatFlex **its own**
  token secret so its customers' saved cards can never match Otlop's.

## LYPay (bank transfer + receipt, reviewed by an admin)

This is **not a payment API**, so there are no API keys. The flow:

1. The company account (bank name, account name, IBAN/account number, minimum, note, on/off) lives in the settings
   store under key `lypay`. It's edited by admins (`GET/PUT /api/admin/lypay-settings`).
2. `GET /api/payment/lypay` shows the customer the account to transfer to. The customer transfers from their own
   bank app and uploads a screenshot with `POST /api/payment/lypay` (throttled per account). The app reads the
   receipt on-device (`lypay_receipt_reader.dart`) to prefill the amount.
3. Admins review with `GET admin/lypay-topups`, `…/{id}/receipt` and `…/{id}/open|approve|reject`. **Approve credits
   the wallet once.** Reject requires a reason.
4. `topups:lypay-remind` (every minute) re-alerts admins about requests still unopened after 15 min.
5. Receipts are stored privately (`LypayReceiptStore`).

## Config / env NAMES (values are never in this folder)

Moamalat, the same account as Otlop (copy server to server, never into chat or Git):
`MOAMALAT_MERCHANT_ID`, `MOAMALAT_TERMINAL_ID`, `MOAMALAT_SECRET_KEY` (hex).

ChatFlex's own values:
`MOAMALAT_TOKEN_SECRET` (new random value for ChatFlex).

Non-secret tuning with defaults:
`MOAMALAT_DOMAIN`, `MOAMALAT_QUERY_BASE`, `MOAMALAT_QUERY_TIMEOUT`, `MOAMALAT_MIN_AMOUNT`, `MOAMALAT_MAX_AMOUNT`,
`MOAMALAT_CARD_ON_FILE`, `MOAMALAT_TIMEZONE`.

LYPay: no env keys. The bank account details are entered in the admin panel.
