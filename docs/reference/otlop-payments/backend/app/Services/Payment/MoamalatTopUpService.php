<?php

namespace App\Services\Payment;

use App\Models\OtlopUser;
use App\Models\WalletTopup;
use App\Services\PushNotificationService;
use App\Services\WalletLedgerService;
use Carbon\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use InvalidArgumentException;

/**
 * Wallet top-up by bank card through Moamalat (Libya) hosted checkout — server-authoritative.
 * Ported from the Taxista backend (live-verified 2026-11-02), adapted to Otlop's wallet ledger.
 *
 *  1. the app asks the API to start a top-up -> a wallet_topups row, unique merchant reference, amount fixed here;
 *  2. a signed page of OURS (the only place the checkout is signed with the merchant key) opens the gateway's Lightbox;
 *  3. whatever the page relays is stored as evidence only and triggers a check — it never credits;
 *  4. verify() asks the gateway's own record (FilterTransactions). Only an approved sale for exactly this reference,
 *     amount and currency credits the wallet: REAL money, one WalletLedgerService posting, once, under the row lock.
 *
 * The app never decides that money arrived.
 */
class MoamalatTopUpService
{
    /** Ledger posting label: the customer app's PaymentGateway.cardOnline.name (shown as a credit in its wallet). */
    public const LEDGER_METHOD = 'cardOnline';

    /** ISO code -> numeric code the gateway may answer with. */
    private const NUMERIC_CURRENCY = ['LYD' => '434'];

    /** A gateway answer that closes a top-up for good (the reconcile job stops asking). */
    public const FINAL_FAILURES = ['gateway_declined', 'no_payment_at_gateway'];

    public function isConfigured(): bool
    {
        $key = (string) config('moamalat.secret_key');

        return filled(config('moamalat.merchant_id'))
            && filled(config('moamalat.terminal_id'))
            && $key !== ''
            && strlen($key) % 2 === 0
            && ctype_xdigit($key);
    }

    public function isOfferedTo(OtlopUser $user): bool
    {
        return $this->isConfigured()
            && in_array((string) $user->role, (array) config('moamalat.roles', ['customer']), true);
    }

    public function options(OtlopUser $user): array
    {
        return [
            'available' => $this->isOfferedTo($user),
            'currency' => (string) config('moamalat.currency', 'LYD'),
            'min_amount' => (float) config('moamalat.min_amount'),
            'max_amount' => (float) config('moamalat.max_amount'),
            'card_on_file' => (bool) config('moamalat.card_on_file'),
        ];
    }

    /**
     * Start a top-up: nothing is credited, a pending row is recorded.
     *
     * @throws InvalidArgumentException unavailable | amount | amount_range
     */
    public function initiate(OtlopUser $user, $amount): WalletTopup
    {
        if (! $this->isOfferedTo($user)) {
            throw new InvalidArgumentException('unavailable');
        }
        if (! is_numeric($amount)) {
            throw new InvalidArgumentException('amount');
        }
        $amount = (float) $amount;
        // the wallet ledger keeps 2 decimals: a third would be charged at the bank and lost in the wallet
        if (abs(round($amount, 2) - $amount) > 0.000001) {
            throw new InvalidArgumentException('amount');
        }
        $amount = round($amount, 2);
        if ($amount < (float) config('moamalat.min_amount') || $amount > (float) config('moamalat.max_amount')) {
            throw new InvalidArgumentException('amount_range');
        }

        return WalletTopup::create([
            'id' => (string) Str::uuid(),
            'user_id' => $user->id,
            'gateway' => 'moamalat',
            'merchant_reference' => $this->newReference(),
            'amount' => $amount,
            'amount_minor' => (int) round($amount * (int) config('moamalat.minor_units', 1000)),
            'currency' => strtoupper((string) config('moamalat.currency', 'LYD')),
            'status' => WalletTopup::PENDING,
        ]);
    }

    /**
     * What the hosted page hands to the gateway's checkout script. Contains no secret: only the merchant/terminal ids
     * and the signature.
     */
    public function checkoutParameters(WalletTopup $topup): array
    {
        $timestamp = Carbon::now(config('moamalat.timezone'))->format('YmdHis');

        $fields = [
            'Amount' => (string) $topup->amount_minor,
            'DateTimeLocalTrxn' => $timestamp,
            'MerchantId' => (string) config('moamalat.merchant_id'),
            'MerchantReference' => $topup->merchant_reference,
            'TerminalId' => (string) config('moamalat.terminal_id'),
        ];

        return [
            'MID' => $fields['MerchantId'],
            'TID' => $fields['TerminalId'],
            'AmountTrxn' => $fields['Amount'],
            'MerchantReference' => $fields['MerchantReference'],
            'TrxDateTime' => $timestamp,
            'SecureHash' => $this->sign($fields),
            // Not part of the signature. The gateway's lightbox.js sends ONE fixed, shared customer id unless told
            // otherwise; a card the gateway keeps for one customer must never be offered to another.
            'TokenCustomerId' => $this->tokenCustomerId($topup->user_id),
            'TokenCustomerSession' => $this->tokenSession($topup),
        ];
    }

    /**
     * The customer's identity in the gateway's card vault: stable per customer, unguessable, nothing personal —
     * an HMAC of the internal id shaped like a GUID.
     */
    public function tokenCustomerId($userId): string
    {
        return $this->guidFrom(hash_hmac('sha256', 'otlop|moamalat-token-customer|customer|'.$userId, $this->tokenSecret()));
    }

    /** One fresh, unguessable session id per checkout. */
    public function tokenSession(WalletTopup $topup): string
    {
        return $this->guidFrom(hash_hmac('sha256', 'otlop|moamalat-token-session|'.$topup->id.'|'.$topup->merchant_reference, $this->tokenSecret()));
    }

    /** HMAC-SHA256 over the sorted "k=v&k=v" string, hex key decoded to bytes, upper-case hex — as the gateway expects. */
    public function sign(array $fields): string
    {
        return strtoupper(hash_hmac('sha256', $this->canonical($fields), (string) hex2bin((string) config('moamalat.secret_key'))));
    }

    /**
     * The checkout page relays the gateway's completeCallback here. The answer is kept (sanitised) as evidence and its
     * SecureHash checked for diagnostics only; then the gateway is asked directly (verify()). The page is a messenger:
     * nothing it sends can credit a wallet.
     */
    public function complete(WalletTopup $topup, array $payload): WalletTopup
    {
        DB::transaction(function () use ($topup, $payload) {
            $row = WalletTopup::whereKey($topup->id)->lockForUpdate()->firstOrFail();
            if ($row->status === WalletTopup::PAID) {
                return;
            }
            $variant = $this->isConfigured() ? $this->matchingVariant($payload, strtoupper(trim((string) ($payload['SecureHash'] ?? '')))) : null;
            $row->forceFill([
                'callback_received_at' => $row->callback_received_at ?: Carbon::now(),
                'callback_payload' => json_encode($this->sanitised($payload), JSON_UNESCAPED_UNICODE),
                'callback_signature_ok' => $variant !== null,
            ])->save();
        });

        return $this->verify($topup, 'callback');
    }

    /**
     * Ask the gateway what happened to this top-up and act on it — the ONE crediting decision, used by the page
     * callback, the app's status polling («تحقق مرة أخرى»), the reconcile job and the gateway's notification.
     *
     *  - an approved sale for exactly this reference, amount and currency: credited once;
     *  - approved but another amount/currency, or approved then reversed: needs_review, never credited automatically;
     *  - declined: failed (nothing to credit);
     *  - unknown to the gateway: stays pending; closed as failed once the page has long expired (no callback), or
     *    needs_review when the page said complete but the gateway still shows nothing after an hour;
     *  - gateway unreachable: nothing changes, the next check tries again.
     */
    public function verify(WalletTopup $topup, string $source): WalletTopup
    {
        $fresh = WalletTopup::find($topup->id) ?: $topup;
        if ($fresh->status === WalletTopup::PAID) {
            return $fresh;
        }

        $answer = app(MoamalatGateway::class)->transactionsFor($fresh->merchant_reference, Carbon::parse($fresh->created_at));

        [$row, $event] = DB::transaction(function () use ($fresh, $answer, $source) {
            $row = WalletTopup::whereKey($fresh->id)->lockForUpdate()->firstOrFail();
            $count = (int) $row->gateway_check_count + 1;
            $row->forceFill([
                'gateway_checked_at' => Carbon::now(),
                'gateway_check_count' => $count,
                'next_check_at' => $this->nextCheckAt($count),
            ]);
            if ($row->status === WalletTopup::PAID) {
                // another check credited it while we were asking the gateway
                $row->save();

                return [$row, null];
            }

            if (! $answer['ok']) {
                $row->forceFill(['last_check_result' => $this->label($source).': تعذّر الاستعلام من البنك ('.$answer['error'].')'])->save();

                return [$row, null];
            }

            $sales = array_values(array_filter($answer['transactions'], fn ($t) => in_array($t['type'], ['sale', ''], true)));
            $approved = array_values(array_filter($sales, fn ($t) => $t['status'] === 'approved'));
            $reversed = array_values(array_filter($answer['transactions'], fn ($t) => $t['status'] === 'approved' && $t['type'] !== 'sale' && $t['type'] !== ''));

            if ($approved) {
                $t = $approved[0];
                $row->forceFill(['gateway_status' => 'approved', 'gateway_transaction_id' => $t['transaction_id']]);
                if ($reversed) {
                    $row->forceFill([
                        'status' => WalletTopup::NEEDS_REVIEW,
                        'failure_reason' => 'gateway_reversed',
                        'last_check_result' => $this->label($source).': مدفوعة ثم عُكست لدى البنك ('.$reversed[0]['type'].')',
                    ])->save();

                    return [$row, 'paid_not_credited'];
                }
                $mismatch = $this->evidenceMismatch($row, $t);
                if ($mismatch !== null) {
                    $row->forceFill([
                        'status' => WalletTopup::NEEDS_REVIEW,
                        'failure_reason' => $mismatch,
                        'last_check_result' => $this->label($source).': مؤكدة لدى البنك لكن '.($mismatch === 'amount_mismatch' ? 'المبلغ' : 'العملة').' لا يطابق الطلب',
                    ])->save();

                    return [$row, 'paid_not_credited'];
                }
                if ($row->resolution) {
                    // a person already closed this case: record what the bank says, move nothing
                    $row->forceFill(['last_check_result' => $this->label($source).': مؤكدة لدى البنك — الحالة مغلقة من الإدارة'])->save();

                    return [$row, 'paid_not_credited'];
                }
                $row->forceFill(['last_check_result' => $this->label($source).': مؤكدة لدى البنك ('.$t['at'].') وشُحنت المحفظة']);

                return [$this->settle($row, 'gateway_api'), 'credited'];
            }

            if ($sales) {
                $row->forceFill([
                    'gateway_status' => 'declined',
                    'status' => WalletTopup::FAILED,
                    'failure_reason' => 'gateway_declined',
                    'next_check_at' => null,
                    'last_check_result' => $this->label($source).': رفضها البنك ('.$sales[0]['status'].') — لم يُخصم شيء',
                ])->save();

                return [$row, null];
            }

            // the gateway has no transaction for this reference (yet)
            $row->forceFill(['gateway_status' => 'not_found']);
            $age = Carbon::parse($row->created_at)->diffInMinutes(Carbon::now());
            if ($row->callback_received_at && $age >= 60) {
                $row->forceFill([
                    'status' => WalletTopup::NEEDS_REVIEW,
                    'failure_reason' => $row->failure_reason ?: 'not_found_after_callback',
                    'last_check_result' => $this->label($source).': صفحة الدفع أبلغت بالنجاح لكن البنك لا يعرض العملية بعد',
                ])->save();

                return [$row, 'stuck'];
            }
            if (! $row->callback_received_at && $age >= (int) config('moamalat.abandon_after_minutes', 120)
                && in_array($row->status, [WalletTopup::PENDING, WalletTopup::FAILED, WalletTopup::CANCELLED], true)) {
                $row->forceFill([
                    'status' => $row->status === WalletTopup::CANCELLED ? WalletTopup::CANCELLED : WalletTopup::FAILED,
                    'failure_reason' => $row->status === WalletTopup::CANCELLED ? $row->failure_reason : 'no_payment_at_gateway',
                    'next_check_at' => null,
                    'last_check_result' => $this->label($source).': لا توجد عملية لدى البنك — لم يُخصم شيء',
                ])->save();

                return [$row, null];
            }
            $row->forceFill(['last_check_result' => $this->label($source).': لا توجد عملية لدى البنك حتى الآن'])->save();

            return [$row, null];
        });

        if ($event === 'credited') {
            $this->notifyCustomer($row);
        } elseif ($event !== null) {
            Log::warning('moamalat.topup.'.$event, [
                'topup' => $row->id, 'reference' => $row->merchant_reference, 'user' => $row->user_id,
                'amount' => $row->amount, 'reason' => $row->failure_reason,
            ]);
        }

        return $row;
    }

    /**
     * The app asks for the status (also its «تحقق مرة أخرى»): an unsettled row is checked with the gateway first, at
     * most every few seconds, so polling never floods the gateway.
     */
    public function refreshForApp(WalletTopup $topup): WalletTopup
    {
        if ($topup->status === WalletTopup::PAID || $topup->resolution) {
            return $topup;
        }
        $last = $topup->gateway_checked_at ? Carbon::parse($topup->gateway_checked_at) : null;
        if ($last && $last->diffInSeconds(Carbon::now()) < (int) config('moamalat.recheck_seconds', 6)) {
            return $topup;
        }
        if ((int) $topup->gateway_check_count >= (int) config('moamalat.max_checks', 200)) {
            return $topup;
        }

        return $this->verify($topup, 'app');
    }

    public function markFailed(WalletTopup $topup, string $reason = 'page_error'): WalletTopup
    {
        return $this->markUnpaid($topup, WalletTopup::FAILED, $reason);
    }

    public function markCancelled(WalletTopup $topup): WalletTopup
    {
        return $this->markUnpaid($topup, WalletTopup::CANCELLED, 'cancelled_by_user');
    }

    /** What the page says about a failure is a hint, not a decision: the gateway can still settle a real payment later. */
    private function markUnpaid(WalletTopup $topup, string $status, string $reason): WalletTopup
    {
        return DB::transaction(function () use ($topup, $status, $reason) {
            $row = WalletTopup::whereKey($topup->id)->lockForUpdate()->firstOrFail();
            // a paid top-up never goes backwards because of a client message
            if ($row->status === WalletTopup::PENDING) {
                $row->forceFill(['status' => $status, 'failure_reason' => $reason])->save();
            }

            return $row;
        });
    }

    /**
     * Credit the wallet once and mark the row paid. Called inside a transaction holding the row's lock. The ledger
     * posting is keyed on this top-up (order_id "moamalat-topup:<id>"), so even a second call could not post twice.
     */
    private function settle(WalletTopup $row, string $verifiedBy): WalletTopup
    {
        if ($row->status === WalletTopup::PAID) {
            return $row;
        }

        $posted = app(WalletLedgerService::class)->postDetailed(
            (string) $row->user_id,
            (float) $row->amount,
            self::LEDGER_METHOD,
            'user',
            'moamalat-topup:'.$row->id,
            'Wallet top-up by bank card (Moamalat) '.$row->merchant_reference,
            false,
            'real'
        );
        if ($posted['status'] === WalletLedgerService::IDEMPOTENT) {
            Log::warning('moamalat.topup.already_in_wallet', ['topup' => $row->id, 'reference' => $row->merchant_reference]);
        }

        $row->forceFill([
            'status' => WalletTopup::PAID,
            'failure_reason' => null,
            'verified_by' => $verifiedBy,
            'wallet_transaction_id' => optional($posted['transaction'])->id,
            'next_check_at' => null,
            'credited_at' => Carbon::now(),
        ])->save();
        Log::info('moamalat.topup.credited', ['topup' => $row->id, 'reference' => $row->merchant_reference, 'by' => $verifiedBy]);

        return $row;
    }

    /** Approved at the gateway: does it match what this row asked for? */
    private function evidenceMismatch(WalletTopup $row, array $t): ?string
    {
        if ($t['amount_minor'] === null || $t['amount_minor'] !== (int) $row->amount_minor) {
            return 'amount_mismatch';
        }
        if ($t['currency'] !== null) {
            $accepted = [strtoupper($row->currency), self::NUMERIC_CURRENCY[strtoupper($row->currency)] ?? '-'];
            if (! in_array($t['currency'], $accepted, true)) {
                return 'currency_mismatch';
            }
        }

        return null;
    }

    /** The customer's push, once per top-up. */
    private function notifyCustomer(WalletTopup $row): void
    {
        $claimed = DB::transaction(function () use ($row) {
            $locked = WalletTopup::whereKey($row->id)->lockForUpdate()->first();
            if (! $locked || $locked->customer_notified_at) {
                return false;
            }
            $locked->forceFill(['customer_notified_at' => Carbon::now()])->save();

            return true;
        });
        if (! $claimed) {
            return;
        }
        try {
            $amount = rtrim(rtrim(number_format((float) $row->amount, 2, '.', ''), '0'), '.');
            PushNotificationService::sendToUser(
                (int) $row->user_id,
                'تم شحن محفظتك',
                'أضيف '.$amount.' د.ل إلى محفظتك بالبطاقة البنكية. رقم العملية: '.$row->merchant_reference,
                ['type' => 'wallet_topup', 'topup_id' => (string) $row->id]
            );
        } catch (\Throwable $e) {
            Log::warning('moamalat.topup.customer_push_failed', ['topup' => $row->id, 'message' => $e->getMessage()]);
        }
    }

    /**
     * Diagnostics only: which documented field selection, if any, reproduces the page's SecureHash. Recorded so the
     * signing rule can be learned from real answers; nothing depends on it (Taxista: no variant ever matched live).
     */
    private function matchingVariant(array $payload, string $provided): ?string
    {
        if ($provided === '') {
            return null;
        }
        $fields = [];
        foreach ($payload as $key => $value) {
            if ($key === 'SecureHash' || is_array($value) || is_object($value)) {
                continue;
            }
            $fields[$key] = $this->stringify($value);
        }

        $nonEmpty = static fn (array $set) => array_filter($set, static fn ($v) => $v !== '');
        $withoutDisplay = array_diff_key($fields, array_flip(['DisplayData', 'PayerName', 'ProviderSchemeName']));
        $withoutVault = array_diff_key($fields, array_flip(['CardToken', 'CustomerId', 'Token', 'TokenCard']));
        $documented = array_intersect_key($fields, array_flip(['TxnDate', 'SystemReference', 'NetworkReference', 'MerchantReference', 'Amount', 'Currency', 'PaidThrough', 'PayerAccount', 'PayerName', 'ProviderSchemeName']));
        $ids = ['MerchantId' => (string) config('moamalat.merchant_id'), 'TerminalId' => (string) config('moamalat.terminal_id')];

        $variants = [
            'all_non_empty' => $nonEmpty($fields),
            'all' => $fields,
            'no_display_non_empty' => $nonEmpty($withoutDisplay),
            'no_vault_non_empty' => $nonEmpty($withoutVault),
            'documented_non_empty' => $nonEmpty($documented),
            'documented_with_ids' => $nonEmpty($documented) + $ids,
            'no_vault_with_ids' => $nonEmpty($withoutVault) + $ids,
        ];
        foreach ($variants as $name => $candidate) {
            if ($candidate !== [] && hash_equals($this->sign($candidate), $provided)) {
                return $name;
            }
        }

        return null;
    }

    /** The callback as received, minus anything that must not be stored. */
    private function sanitised(array $payload): array
    {
        $out = [];
        foreach ($payload as $key => $value) {
            if (! is_string($key) || is_array($value) || is_object($value)) {
                continue;
            }
            if ($key === 'PayerAccount') {
                $value = $this->maskedAccount($this->stringify($value));
            } elseif (in_array($key, ['CardToken', 'Token', 'TokenCard'], true)) {
                $value = $value === null || $value === '' ? $value : '[present]';
            } elseif (is_string($value)) {
                $value = mb_substr($value, 0, 200);
            }
            $out[mb_substr($key, 0, 40)] = $value;
            if (count($out) >= 40) {
                break;
            }
        }

        return $out;
    }

    /** Only the last four digits of the payer account are ever kept. */
    private function maskedAccount(?string $account): ?string
    {
        if ($account === null) {
            return null;
        }
        $digits = preg_replace('/\D+/', '', $account);

        return strlen($digits) >= 4 ? '**** '.substr($digits, -4) : null;
    }

    /** When the reconcile job looks again: soon after the payment, then less and less. */
    private function nextCheckAt(int $count): ?Carbon
    {
        $minutes = [1, 2, 5, 10, 20, 40, 60, 120, 240, 480, 720, 1440, 1440, 1440];
        if ($count > count($minutes)) {
            return null;
        }

        return Carbon::now()->addMinutes($minutes[$count - 1]);
    }

    private function label(string $source): string
    {
        return [
            'callback' => 'عند عودة صفحة الدفع', 'app' => 'تحقق من التطبيق', 'job' => 'المطابقة الدورية',
            'notification' => 'إشعار البنك', 'admin' => 'تحقق الإدارة',
        ][$source] ?? $source;
    }

    private function tokenSecret(): string
    {
        return (string) (config('moamalat.token_secret') ?: config('app.key'));
    }

    private function guidFrom(string $hex): string
    {
        $h = substr($hex, 0, 32);
        // Version 4 / RFC 4122 variant bits, so a strict GUID parser accepts it.
        $h[12] = '4';
        $h[16] = dechex((hexdec($h[16]) & 0x3) | 0x8);

        return substr($h, 0, 8).'-'.substr($h, 8, 4).'-'.substr($h, 12, 4).'-'.substr($h, 16, 4).'-'.substr($h, 20, 12);
    }

    private function canonical(array $fields): string
    {
        ksort($fields);
        $parts = [];
        foreach ($fields as $key => $value) {
            $parts[] = $key.'='.$value;
        }

        return implode('&', $parts);
    }

    private function newReference(): string
    {
        do {
            // Short and easy to read out to support: "OT" + 8 characters without look-alikes (no 0/O, 1/I/L).
            $alphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
            $reference = 'OT';
            for ($i = 0; $i < 8; $i++) {
                $reference .= $alphabet[random_int(0, strlen($alphabet) - 1)];
            }
        } while (WalletTopup::where('merchant_reference', $reference)->exists());

        return $reference;
    }

    private function stringify($value): string
    {
        if (is_bool($value)) {
            return $value ? 'true' : 'false';
        }

        return (string) $value;
    }
}
