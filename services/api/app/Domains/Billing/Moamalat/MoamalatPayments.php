<?php

namespace App\Domains\Billing\Moamalat;

use App\Domains\Billing\Referrals;
use App\Domains\Billing\Wallet;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;

/**
 * Buying a plan with a bank card through Moamalat's hosted Lightbox, ported from Otlop.
 *
 *  1. the app starts a payment for a plan: a card_payments row, CFX reference, price fixed here;
 *  2. our own signed page opens the Lightbox (the only place the checkout is signed);
 *  3. whatever the page relays is evidence only and triggers a check, it never grants;
 *  4. verify() asks the gateway's own record. Only an approved sale for exactly this reference,
 *     amount and currency grants the plan, once, under the row lock.
 */
final class MoamalatPayments
{
    public const PENDING = 'pending';

    public const PAID = 'paid';

    public const FAILED = 'failed';

    public const CANCELLED = 'cancelled';

    public const NEEDS_REVIEW = 'needs_review';

    /** ISO code -> numeric code the gateway may answer with. */
    private const NUMERIC_CURRENCY = ['LYD' => '434'];

    public function __construct(private Wallet $wallet, private MoamalatGateway $gateway) {}

    public function available(): bool
    {
        return MoamalatSigner::configured();
    }

    /** Starts a payment for an active plan, or null when the plan can't be bought by card. */
    public function start(int $userId, string $planCode): ?object
    {
        $plan = DB::table('plans')->where('code', $planCode)->where('code', '!=', Referrals::BONUS_PLAN)->where('active', true)->first();
        if (! $this->available() || ! $plan || (int) $plan->price_minor <= 0 || strtoupper((string) $plan->currency) !== 'LYD') {
            return null;
        }
        $id = (string) Str::uuid();
        DB::table('card_payments')->insert([
            'id' => $id, 'user_id' => $userId, 'plan_id' => $plan->id, 'gateway' => 'moamalat',
            'merchant_reference' => $this->newReference(), 'amount_minor' => (int) $plan->price_minor,
            'currency' => 'LYD', 'status' => self::PENDING, 'created_at' => now(), 'updated_at' => now(),
        ]);

        return $this->find($id);
    }

    public function find(string $id): ?object
    {
        return Str::isUuid($id) ? DB::table('card_payments')->where('id', $id)->first() : null;
    }

    /**
     * What the hosted page hands to the Lightbox. No secret: only the ids and the signature.
     *
     * @return array<string, string>
     */
    public function checkoutParameters(object $payment): array
    {
        $timestamp = Carbon::now((string) config('moamalat.timezone'))->format('YmdHis');
        $fields = [
            'Amount' => (string) $payment->amount_minor,
            'DateTimeLocalTrxn' => $timestamp,
            'MerchantId' => (string) config('moamalat.merchant_id'),
            'MerchantReference' => (string) $payment->merchant_reference,
            'TerminalId' => (string) config('moamalat.terminal_id'),
        ];

        return [
            'MID' => $fields['MerchantId'], 'TID' => $fields['TerminalId'], 'AmountTrxn' => $fields['Amount'],
            'MerchantReference' => $fields['MerchantReference'], 'TrxDateTime' => $timestamp,
            'SecureHash' => MoamalatSigner::sign($fields),
            // The Lightbox otherwise sends one shared customer id: a saved card must never be offered to someone else.
            'TokenCustomerId' => $this->guid('chatflex|moamalat-token-customer|'.$payment->user_id),
            'TokenCustomerSession' => $this->guid('chatflex|moamalat-token-session|'.$payment->id.'|'.$payment->merchant_reference),
        ];
    }

    /** The page relays the Lightbox's answer: kept as evidence, then the gateway is asked. */
    public function complete(object $payment, array $payload): object
    {
        DB::table('card_payments')->where('id', $payment->id)->where('status', '!=', self::PAID)->update([
            'callback_received_at' => $payment->callback_received_at ?? now(),
            'callback_payload' => json_encode($this->sanitised($payload), JSON_UNESCAPED_UNICODE),
            'updated_at' => now(),
        ]);

        return $this->verify($payment, 'callback');
    }

    /** What the page says about a failure is a hint: the gateway can still settle a real payment later. */
    public function markUnpaid(object $payment, string $status, string $reason): object
    {
        DB::table('card_payments')->where('id', $payment->id)->where('status', self::PENDING)
            ->update(['status' => $status, 'failure_reason' => $reason, 'updated_at' => now()]);

        return $this->find($payment->id);
    }

    /** The app's polling: an unsettled payment is checked with the gateway, at most every few seconds. */
    public function refreshForApp(object $payment): object
    {
        if ($payment->status === self::PAID) {
            return $payment;
        }
        $last = $payment->gateway_checked_at ? Carbon::parse($payment->gateway_checked_at) : null;
        if ($last && $last->diffInSeconds(now()) < (int) config('moamalat.recheck_seconds', 6)) {
            return $payment;
        }
        if ((int) $payment->gateway_check_count >= (int) config('moamalat.max_checks', 200)) {
            return $payment;
        }

        return $this->verify($payment, 'app');
    }

    /**
     * Asks the gateway what happened and acts on it: the one granting decision.
     *  - approved sale for exactly this reference, amount and currency: the plan is granted once;
     *  - approved but another amount or currency, or reversed: needs_review, never granted automatically;
     *  - declined: failed;
     *  - unknown to the gateway: stays pending, closed after the page has long expired;
     *  - gateway unreachable: nothing changes, the next check tries again.
     */
    public function verify(object $payment, string $source): object
    {
        $fresh = $this->find($payment->id) ?? $payment;
        if ($fresh->status === self::PAID) {
            return $fresh;
        }
        $answer = $this->gateway->transactionsFor((string) $fresh->merchant_reference, Carbon::parse($fresh->created_at));

        $event = DB::transaction(function () use ($fresh, $answer, $source) {
            $row = DB::table('card_payments')->where('id', $fresh->id)->lockForUpdate()->first();
            $count = (int) $row->gateway_check_count + 1;
            $update = ['gateway_checked_at' => now(), 'gateway_check_count' => $count, 'next_check_at' => $this->nextCheckAt($count), 'updated_at' => now()];
            if ($row->status === self::PAID) {
                DB::table('card_payments')->where('id', $row->id)->update($update);

                return null;
            }
            if (! $answer['ok']) {
                DB::table('card_payments')->where('id', $row->id)->update($update + ['last_check_result' => $source.': gateway '.$answer['error']]);

                return null;
            }
            $sales = array_values(array_filter($answer['transactions'], fn ($t) => in_array($t['type'], ['sale', ''], true)));
            $approved = array_values(array_filter($sales, fn ($t) => $t['status'] === 'approved'));
            $reversed = array_filter($answer['transactions'], fn ($t) => $t['status'] === 'approved' && ! in_array($t['type'], ['sale', ''], true));

            if ($approved) {
                $sale = $approved[0];
                $update += ['gateway_status' => 'approved', 'gateway_transaction_id' => $sale['transaction_id']];
                $problem = $reversed ? 'gateway_reversed' : $this->mismatch($row, $sale);
                if ($problem !== null) {
                    DB::table('card_payments')->where('id', $row->id)->update($update + [
                        'status' => self::NEEDS_REVIEW, 'failure_reason' => $problem, 'last_check_result' => $source.': approved but '.$problem,
                    ]);

                    return 'needs_review';
                }
                $plan = DB::table('plans')->where('id', $row->plan_id)->first();
                $subscriptionId = $this->wallet->grant((int) $row->user_id, $plan, 'moamalat', 'moamalat:'.$row->merchant_reference, null);
                DB::table('card_payments')->where('id', $row->id)->update($update + [
                    'status' => self::PAID, 'failure_reason' => null, 'subscription_id' => $subscriptionId,
                    'paid_at' => now(), 'next_check_at' => null, 'last_check_result' => $source.': approved, plan granted',
                ]);

                return 'paid';
            }
            if ($sales) {
                DB::table('card_payments')->where('id', $row->id)->update($update + [
                    'gateway_status' => 'declined', 'status' => self::FAILED, 'failure_reason' => 'gateway_declined',
                    'next_check_at' => null, 'last_check_result' => $source.': declined ('.$sales[0]['status'].')',
                ]);

                return null;
            }
            $update['gateway_status'] = 'not_found';
            $age = Carbon::parse($row->created_at)->diffInMinutes(now());
            if ($row->callback_received_at && $age >= 60) {
                DB::table('card_payments')->where('id', $row->id)->update($update + [
                    'status' => self::NEEDS_REVIEW, 'failure_reason' => 'not_found_after_callback',
                    'last_check_result' => $source.': page said complete, gateway shows nothing',
                ]);

                return 'needs_review';
            }
            if (! $row->callback_received_at && $age >= (int) config('moamalat.abandon_after_minutes', 120)) {
                DB::table('card_payments')->where('id', $row->id)->update($update + [
                    'status' => $row->status === self::CANCELLED ? self::CANCELLED : self::FAILED,
                    'failure_reason' => $row->status === self::CANCELLED ? $row->failure_reason : 'no_payment_at_gateway',
                    'next_check_at' => null, 'last_check_result' => $source.': no payment at the gateway',
                ]);

                return null;
            }
            DB::table('card_payments')->where('id', $row->id)->update($update + ['last_check_result' => $source.': not at the gateway yet']);

            return null;
        });

        if ($event !== null) {
            Log::info('moamalat.payment.'.$event, ['payment' => $fresh->id, 'reference' => $fresh->merchant_reference]);
        }

        return $this->find($fresh->id);
    }

    /** @param  array<string, mixed>  $sale */
    private function mismatch(object $row, array $sale): ?string
    {
        if ($sale['amount_minor'] === null || $sale['amount_minor'] !== (int) $row->amount_minor) {
            return 'amount_mismatch';
        }
        if ($sale['currency'] !== null && ! in_array($sale['currency'], [strtoupper($row->currency), self::NUMERIC_CURRENCY[strtoupper($row->currency)] ?? '-'], true)) {
            return 'currency_mismatch';
        }

        return null;
    }

    /**
     * The callback as received, minus anything that must not be stored.
     *
     * @param  array<string, mixed>  $payload
     * @return array<string, mixed>
     */
    private function sanitised(array $payload): array
    {
        $kept = [];
        foreach ($payload as $key => $value) {
            if (! is_string($key) || is_array($value) || is_object($value)) {
                continue;
            }
            if ($key === 'PayerAccount') {
                $digits = preg_replace('/\D+/', '', (string) $value);
                $value = strlen($digits) >= 4 ? '**** '.substr($digits, -4) : null;
            } elseif (in_array($key, ['CardToken', 'Token', 'TokenCard'], true)) {
                $value = $value === null || $value === '' ? $value : '[present]';
            } elseif (is_string($value)) {
                $value = mb_substr($value, 0, 200);
            }
            $kept[mb_substr($key, 0, 40)] = $value;
            if (count($kept) >= 40) {
                break;
            }
        }

        return $kept;
    }

    private function nextCheckAt(int $count): ?Carbon
    {
        $minutes = [1, 2, 5, 10, 20, 40, 60, 120, 240, 480, 720, 1440, 1440, 1440];

        return $count > count($minutes) ? null : now()->addMinutes($minutes[$count - 1]);
    }

    private function guid(string $subject): string
    {
        $hex = substr(hash_hmac('sha256', $subject, (string) (config('moamalat.token_secret') ?: config('app.key'))), 0, 32);
        $hex[12] = '4';
        $hex[16] = dechex((hexdec($hex[16]) & 0x3) | 0x8);

        return substr($hex, 0, 8).'-'.substr($hex, 8, 4).'-'.substr($hex, 12, 4).'-'.substr($hex, 16, 4).'-'.substr($hex, 20, 12);
    }

    /** CFX + 8 characters without look-alikes, easy to read out to support, never like Otlop's "OT…". */
    private function newReference(): string
    {
        $alphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
        do {
            $reference = (string) config('moamalat.reference_prefix', 'CFX');
            for ($i = 0; $i < 8; $i++) {
                $reference .= $alphabet[random_int(0, strlen($alphabet) - 1)];
            }
        } while (DB::table('card_payments')->where('merchant_reference', $reference)->exists());

        return $reference;
    }
}
