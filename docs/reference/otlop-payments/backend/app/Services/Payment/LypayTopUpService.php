<?php

namespace App\Services\Payment;

use App\Models\LypayTopup;
use App\Models\OtlopUser;
use App\Models\Setting;
use App\Services\PushNotificationService;
use App\Services\WalletLedgerService;
use Carbon\Carbon;
use Illuminate\Database\QueryException;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;

/**
 * «شحن بتحويل LYPay» — wallet top-up by bank transfer, reviewed by an admin. Ported from Taxista's LypayTopups (live), adapted
 * to Otlop: OtlopUser, the wallet ledger, the generic settings store (key "lypay") and the admin API.
 *
 *  sent ── an admin opens it ──> checking ──> approved (wallet credited in the same transaction, REAL money, once)
 *                                          └─> rejected (with the reason the customer reads)
 *
 * One open request per customer (row lock + a unique open_user_id). The screenshot lives on the private disk; the hash of the
 * bytes sent marks a picture that came before (the admin decides, nothing is refused for it). A request still "sent" after
 * REMIND_MINUTES alerts the admins once more (topups:lypay-remind).
 */
class LypayTopUpService
{
    public const SETTING_KEY = 'lypay';
    /** Ledger posting label (the customer app's wallet history shows it as a credit). */
    public const LEDGER_METHOD = 'lypayTransfer';
    public const REMIND_MINUTES = 15;
    public const DEFAULT_MIN = 10.0;
    /** Sanity bound on what an admin can credit in one approval (a typo guard, not a customer-side limit). */
    public const MAX_CREDIT = 100000.0;

    public function __construct(private LypayReceiptStore $receipts)
    {
    }

    /* ------------------------------------------------------------------ the company account (settings) */

    /** @return array{active: bool, bank_name: string, account_name: string, iban: string, account_number: string, min_amount: float, note: ?string} */
    public function settings(): array
    {
        $v = (array) (Setting::where('key', self::SETTING_KEY)->value('value') ?? []);
        $note = trim((string) ($v['note'] ?? ''));

        return [
            'active' => (bool) ($v['active'] ?? false),
            'bank_name' => (string) ($v['bank_name'] ?? ''),
            'account_name' => (string) ($v['account_name'] ?? ''),
            'iban' => (string) ($v['iban'] ?? ''),
            'account_number' => (string) ($v['account_number'] ?? ''),
            'min_amount' => isset($v['min_amount']) && is_numeric($v['min_amount']) ? max(1.0, (float) $v['min_amount']) : self::DEFAULT_MIN,
            'note' => $note !== '' ? $note : null,
        ];
    }

    /** Switched on AND there is an account to transfer to. */
    public function isOpen(): bool
    {
        $s = $this->settings();

        return $s['active'] && $s['account_name'] !== '' && ($s['iban'] !== '' || $s['account_number'] !== '');
    }

    public function isOfferedTo($user): bool
    {
        return $user instanceof OtlopUser && $user->isCustomer() && $this->isOpen();
    }

    /**
     * Normalise and validate what the admin typed.
     *
     * @return array{0: array, 1: array<string, list<string>>} [values, errors]
     */
    public function normaliseSettings(array $in): array
    {
        $errors = [];
        $iban = strtoupper(preg_replace('/\s+/', '', (string) ($in['iban'] ?? '')));
        if ($iban !== '' && ! preg_match('/^LY\d{2}[0-9A-Z]{10,30}$/', $iban)) {
            $errors['iban'][] = 'الآيبان الليبي يبدأ بـ LY ثم رقمين ثم أرقام الحساب.';
        }
        $account = preg_replace('/\s+/', '', (string) ($in['account_number'] ?? ''));
        if ($account !== '' && ! preg_match('/^\d{4,30}$/', $account)) {
            $errors['account_number'][] = 'رقم الحساب أرقام فقط.';
        }
        $min = $in['min_amount'] ?? self::DEFAULT_MIN;
        if (! is_numeric($min) || (float) $min < 1 || (float) $min > 100000) {
            $errors['min_amount'][] = 'أقل مبلغ بين 1 و100000 د.ل.';
        }
        $active = filter_var($in['active'] ?? false, FILTER_VALIDATE_BOOLEAN, FILTER_NULL_ON_FAILURE);
        if ($active === null) {
            $errors['active'][] = 'قيمة التشغيل غير صحيحة.';
        }
        $fields = ['bank_name' => 80, 'account_name' => 120, 'note' => 300];
        $text = [];
        foreach ($fields as $field => $max) {
            $value = trim(preg_replace('/\s+/u', ' ', (string) ($in[$field] ?? '')));
            if (mb_strlen($value) > $max) {
                $errors[$field][] = 'النص أطول من '.$max.' حرفًا.';
            }
            $text[$field] = $value;
        }
        if ($active && ($text['account_name'] === '' || ($iban === '' && $account === ''))) {
            $errors['active'][] = 'اكتب اسم الحساب والآيبان أو رقم الحساب قبل التشغيل.';
        }

        return [[
            'active' => (bool) $active,
            'bank_name' => $text['bank_name'],
            'account_name' => $text['account_name'],
            'iban' => $iban,
            'account_number' => $account,
            'min_amount' => is_numeric($min) ? round((float) $min, 2) : self::DEFAULT_MIN,
            'note' => $text['note'] !== '' ? $text['note'] : null,
        ], $errors];
    }

    public function saveSettings(array $values, string $actor): array
    {
        Setting::updateOrCreate(['key' => self::SETTING_KEY], ['value' => $values]);
        Log::info('lypay.settings_saved', ['by' => $actor, 'active' => $values['active'], 'iban_end' => substr($values['iban'], -4),
            'min_amount' => $values['min_amount']]);

        return $this->settings();
    }

    /* ------------------------------------------------------------------ the customer's side */

    public function forCustomer(OtlopUser $user): array
    {
        $s = $this->settings();
        $open = LypayTopup::where('user_id', $user->id)->whereIn('status', LypayTopup::OPEN)->latest('id')->first();

        return [
            'available' => $this->isOfferedTo($user),
            'account' => ['bank_name' => $s['bank_name'], 'account_name' => $s['account_name'], 'iban' => $s['iban'], 'account_number' => $s['account_number']],
            'min_amount' => $s['min_amount'],
            'note' => $s['note'],
            'open_request' => $open ? $this->present($open) : null,
        ];
    }

    public function openRequestOf(OtlopUser $user): ?LypayTopup
    {
        return LypayTopup::where('user_id', $user->id)->whereIn('status', LypayTopup::OPEN)->latest('id')->first();
    }

    /**
     * A new request. $amount is already validated (> 0, ≥ min) by the caller.
     *
     * @throws LypayException open_request_exists | invalid_receipt
     */
    public function submit(OtlopUser $user, float $amount, UploadedFile $receipt, ?float $ocrAmount, ?string $ocrReference): LypayTopup
    {
        if ($open = $this->openRequestOf($user)) {
            throw new LypayException('open_request_exists', $open);
        }
        try {
            $stored = $this->receipts->store($receipt);
        } catch (\InvalidArgumentException $e) {
            throw new LypayException('invalid_receipt');
        }

        try {
            $row = DB::transaction(function () use ($user, $amount, $stored, $ocrAmount, $ocrReference) {
                // one open request per customer: the lock serialises a double tap, the unique open_user_id is the last word
                OtlopUser::whereKey($user->id)->lockForUpdate()->first();
                if ($open = $this->openRequestOf($user)) {
                    return $open;
                }

                return LypayTopup::create([
                    'reference' => $this->newReference(),
                    'user_id' => $user->id,
                    'open_user_id' => $user->id,
                    'currency' => 'LYD',
                    'amount_claimed' => $amount,
                    'ocr_amount' => $ocrAmount,
                    'ocr_reference' => $ocrReference,
                    'receipt_path' => $stored['path'],
                    'receipt_mime' => $stored['mime'],
                    'receipt_hash' => $stored['hash'],
                    'duplicate_of' => LypayTopup::where('receipt_hash', $stored['hash'])->orderBy('id')->value('id'),
                    'status' => LypayTopup::SENT,
                ]);
            });
        } catch (QueryException $e) {
            $row = $this->openRequestOf($user);
            if (! $row) {
                $this->receipts->delete($stored['path']);
                throw $e;
            }
        }
        if ($row->receipt_path !== $stored['path']) {
            // another tap won the race: keep its request, drop this copy of the picture
            $this->receipts->delete($stored['path']);
            throw new LypayException('open_request_exists', $row);
        }
        $this->alertAdmins($row, false);

        return $row;
    }

    public function findForCustomer(OtlopUser $user, string $reference): ?LypayTopup
    {
        return LypayTopup::where('user_id', $user->id)->where('reference', strtoupper(trim($reference)))->first();
    }

    /** REQUEST — what the customer app shows. */
    public function present(LypayTopup $r): array
    {
        return [
            'reference' => $r->reference,
            'status' => $r->status,
            'amount' => round((float) $r->amount_claimed, 2),
            'amount_credited' => $r->amount_credited !== null ? round((float) $r->amount_credited, 2) : null,
            'reject_reason' => $r->status === LypayTopup::REJECTED ? $r->reject_reason : null,
            'sent_at' => $this->iso($r->created_at),
            'checking_at' => $this->iso($r->checking_at),
            'reviewed_at' => $this->iso($r->reviewed_at),
        ];
    }

    /* ------------------------------------------------------------------ the admin's side */

    /** ADMIN_ROW = REQUEST + what only the admin sees. */
    public function presentForAdmin(LypayTopup $r): array
    {
        $u = $r->relationLoaded('user') ? $r->user : null;

        return ['id' => (int) $r->id] + $this->present($r) + [
            'ocr_amount' => $r->ocr_amount !== null ? round((float) $r->ocr_amount, 2) : null,
            'ocr_reference' => $r->ocr_reference,
            'amount_mismatch' => $r->ocr_amount !== null && abs((float) $r->ocr_amount - (float) $r->amount_claimed) > 0.001,
            'receipt_duplicate' => $r->duplicate_of !== null,
            'reviewed_by' => $r->reviewed_by,
            'note' => $r->note,
            'customer' => $u ? ['id' => (int) $u->id, 'name' => $u->fullName(), 'phone' => $this->phone($u)] : null,
        ];
    }

    public function openCount(): int
    {
        return LypayTopup::whereIn('status', LypayTopup::OPEN)->count();
    }

    /** Requests nobody opened for REMIND_MINUTES (the Admin badge can show these as urgent). */
    public function overdueCount(): int
    {
        return LypayTopup::where('status', LypayTopup::SENT)->where('created_at', '<=', Carbon::now()->subMinutes(self::REMIND_MINUTES))->count();
    }

    public function detail(LypayTopup $r): array
    {
        $r->loadMissing('user');
        $u = $r->user;
        $history = LypayTopup::where('user_id', $r->user_id)->where('id', '!=', $r->id)->orderByDesc('id')->limit(10)->get()
            ->map(fn (LypayTopup $h) => ['id' => (int) $h->id] + $this->present($h))->all();

        return array_merge($this->presentForAdmin($r), [
            'customer' => $u ? ['id' => (int) $u->id, 'name' => $u->fullName(), 'phone' => $this->phone($u), 'wallet_amount' => round((float) $u->wallet_amount, 2)] : null,
            'history' => $history,
            'duplicate_of' => $r->duplicate_of ? LypayTopup::whereKey($r->duplicate_of)->value('reference') : null,
        ]);
    }

    /** The admin opened it: the customer's line moves to «جاري التأكد من الحوالة». Idempotent. */
    public function open(LypayTopup $r, string $actor): LypayTopup
    {
        LypayTopup::whereKey($r->id)->where('status', LypayTopup::SENT)
            ->update(['status' => LypayTopup::CHECKING, 'checking_at' => Carbon::now(), 'reviewed_by' => $actor, 'updated_at' => Carbon::now()]);

        return $r->fresh();
    }

    /**
     * «موافق، اشحن»: credits the wallet and closes the request in ONE transaction under the row lock; a second call (or a
     * concurrent one) finds it approved and returns it unchanged. The ledger posting is keyed on the request too.
     *
     * @return array{0: LypayTopup, 1: bool} [row, already approved before this call]
     * @throws LypayException already_rejected | invalid_amount
     */
    public function approve(LypayTopup $r, ?float $amount, ?string $note, string $actor): array
    {
        [$row, $already] = DB::transaction(function () use ($r, $amount, $note, $actor) {
            $row = LypayTopup::whereKey($r->id)->lockForUpdate()->firstOrFail();
            if ($row->status === LypayTopup::APPROVED) {
                return [$row, true];
            }
            if ($row->status === LypayTopup::REJECTED) {
                throw new LypayException('already_rejected', $row);
            }
            $credit = round($amount ?? (float) $row->amount_claimed, 2);
            if ($credit <= 0 || $credit > self::MAX_CREDIT) {
                throw new LypayException('invalid_amount', $row);
            }

            $posted = app(WalletLedgerService::class)->postDetailed(
                (string) $row->user_id,
                $credit,
                self::LEDGER_METHOD,
                'user',
                'lypay-topup:'.$row->id,
                'Wallet top-up by LYPay transfer '.$row->reference,
                false,
                'real'
            );
            if ($posted['status'] === WalletLedgerService::IDEMPOTENT) {
                Log::warning('lypay.topup.already_in_wallet', ['topup' => $row->id, 'reference' => $row->reference]);
            }
            $now = Carbon::now();
            $row->forceFill([
                'status' => LypayTopup::APPROVED,
                'open_user_id' => null,
                'amount_credited' => $credit,
                'note' => $note !== null && trim($note) !== '' ? mb_substr(trim($note), 0, 500) : null,
                'reviewed_by' => $actor,
                'checking_at' => $row->checking_at ?: $now,
                'reviewed_at' => $now,
                'wallet_transaction_id' => optional($posted['transaction'])->id,
            ])->save();

            return [$row, false];
        });

        if (! $already) {
            Log::info('lypay.topup.approved', ['topup' => $row->id, 'reference' => $row->reference, 'user' => $row->user_id,
                'claimed' => $row->amount_claimed, 'credited' => $row->amount_credited, 'by' => $actor]);
            $this->pushCustomer($row, 'تم شحن محفظتك', 'أضيف '.$this->plain((float) $row->amount_credited).' د.ل إلى محفظتك عبر LYPay. رقم الطلب: '.$row->reference);
        }

        return [$row, $already];
    }

    /**
     * @return array{0: LypayTopup, 1: bool} [row, already rejected before this call]
     * @throws LypayException already_approved
     */
    public function reject(LypayTopup $r, string $reason, string $actor): array
    {
        $reason = mb_substr(trim(preg_replace('/\s+/u', ' ', $reason)), 0, 200);
        [$row, $already] = DB::transaction(function () use ($r, $reason, $actor) {
            $row = LypayTopup::whereKey($r->id)->lockForUpdate()->firstOrFail();
            if ($row->status === LypayTopup::REJECTED) {
                return [$row, true];
            }
            if ($row->status === LypayTopup::APPROVED) {
                throw new LypayException('already_approved', $row);
            }
            $now = Carbon::now();
            $row->forceFill([
                'status' => LypayTopup::REJECTED,
                'open_user_id' => null,
                'reject_reason' => $reason,
                'reviewed_by' => $actor,
                'checking_at' => $row->checking_at ?: $now,
                'reviewed_at' => $now,
            ])->save();

            return [$row, false];
        });

        if (! $already) {
            Log::info('lypay.topup.rejected', ['topup' => $row->id, 'reference' => $row->reference, 'user' => $row->user_id, 'by' => $actor]);
            $this->pushCustomer($row, 'تعذّر تأكيد التحويل', $reason.' — رقم الطلب: '.$row->reference);
        }

        return [$row, $already];
    }

    /** Every minute: a request still "sent" after REMIND_MINUTES alerts the admins once more (once per request). */
    public function remind(): int
    {
        $n = 0;
        $due = LypayTopup::where('status', LypayTopup::SENT)->whereNull('reminded_at')
            ->where('created_at', '<=', Carbon::now()->subMinutes(self::REMIND_MINUTES))->orderBy('id')->limit(50)->get();
        foreach ($due as $r) {
            if (LypayTopup::whereKey($r->id)->where('status', LypayTopup::SENT)->whereNull('reminded_at')->update(['reminded_at' => Carbon::now()])) {
                $this->alertAdmins($r, true);
                $n++;
            }
        }

        return $n;
    }

    /* ------------------------------------------------------------------ helpers */

    /**
     * Otlop has no admin push/mail channel (Admin learns of new work by polling count endpoints, like the card-complaints
     * badge): the admin side reads GET admin/lypay-topups/count (open + overdue). This leaves a log line for every new
     * request and every reminder so log monitoring can page someone.
     * TODO(lypay): push/mail the on-duty admin once Otlop has an admin alert channel (Taxista: WebNotification + owner Gmail).
     */
    private function alertAdmins(LypayTopup $r, bool $reminder): void
    {
        try {
            Log::warning($reminder ? 'lypay.topup.waiting' : 'lypay.topup.new', [
                'topup' => $r->id, 'reference' => $r->reference, 'user' => $r->user_id, 'amount' => (float) $r->amount_claimed,
                'duplicate_of' => $r->duplicate_of, 'minutes' => $reminder ? self::REMIND_MINUTES : 0, 'open' => $this->openCount(),
            ]);
        } catch (\Throwable $e) {
            // an alert must never break the customer's request
        }
    }

    private function pushCustomer(LypayTopup $r, string $title, string $body): void
    {
        try {
            PushNotificationService::sendToUser((int) $r->user_id, $title, $body, ['type' => 'lypay_topup', 'reference' => $r->reference]);
        } catch (\Throwable $e) {
            Log::warning('lypay.topup.customer_push_failed', ['topup' => $r->id, 'message' => $e->getMessage()]);
        }
    }

    private function newReference(): string
    {
        // Short and easy to read out to support: "LP" + 8 characters without look-alikes (no 0/O, 1/I/L).
        $alphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
        do {
            $reference = 'LP';
            for ($i = 0; $i < 8; $i++) {
                $reference .= $alphabet[random_int(0, strlen($alphabet) - 1)];
            }
        } while (LypayTopup::where('reference', $reference)->exists());

        return $reference;
    }

    private function phone(OtlopUser $u): string
    {
        return trim((string) $u->country_code.' '.(string) $u->phone_number);
    }

    private function iso($value): ?string
    {
        return $value ? Carbon::parse($value)->toIso8601String() : null;
    }

    public function plain(float $value): string
    {
        return rtrim(rtrim(number_format($value, 2, '.', ''), '0'), '.');
    }
}
