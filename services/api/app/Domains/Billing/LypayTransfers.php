<?php

namespace App\Domains\Billing;

use App\Domains\Notifications\PushNotifier;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/**
 * Buying a plan by bank transfer (LYPay), ported from Otlop. Nothing a customer sends grants a
 * plan: the owner checks the receipt against the bank and approves, and approval grants once.
 */
final class LypayTransfers
{
    public const MAX_BYTES = 10 * 1024 * 1024;

    /** What the file's own bytes may be, and the extension it is stored with. */
    private const IMAGES = ['image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp', 'image/heic' => 'heic', 'image/heif' => 'heic'];

    public function __construct(private Wallet $wallet) {}

    /** @return array{enabled: bool, bank_name: ?string, account_name: ?string, account_number: ?string, iban: ?string, note: ?string} */
    public function settings(): array
    {
        $row = DB::table('lypay_settings')->orderBy('id')->first();

        return [
            'enabled' => (bool) ($row->enabled ?? false), 'bank_name' => $row->bank_name ?? null,
            'account_name' => $row->account_name ?? null, 'account_number' => $row->account_number ?? null,
            'iban' => $row->iban ?? null, 'note' => $row->note ?? null,
        ];
    }

    /** @param  array<string, mixed>  $values */
    public function saveSettings(array $values): array
    {
        $row = DB::table('lypay_settings')->orderBy('id')->first();
        $values['updated_at'] = now();
        if ($row) {
            DB::table('lypay_settings')->where('id', $row->id)->update($values);
        } else {
            DB::table('lypay_settings')->insert($values + ['created_at' => now()]);
        }

        return $this->settings();
    }

    /** Offered only when the owner switched it on and gave an account to transfer to. */
    public function available(): bool
    {
        $settings = $this->settings();

        return $settings['enabled'] && (filled($settings['account_number']) || filled($settings['iban']));
    }

    /**
     * Records a transfer request. Returns null when the file isn't an image we accept, or the
     * plan can't be bought; throws when the customer already has an open request.
     *
     * @throws UniqueConstraintViolationException
     */
    public function submit(int $userId, string $planCode, UploadedFile $receipt): ?object
    {
        $plan = DB::table('plans')->where('code', $planCode)->where('code', '!=', Referrals::BONUS_PLAN)->where('active', true)->first();
        $mime = $receipt->isValid() && $receipt->getSize() <= self::MAX_BYTES ? (string) (new \finfo(FILEINFO_MIME_TYPE))->file($receipt->getRealPath()) : '';
        if (! $plan || (int) $plan->price_minor <= 0 || ! isset(self::IMAGES[$mime])) {
            return null;
        }
        $hash = hash_file('sha256', $receipt->getRealPath());
        $path = 'lypay/'.Str::uuid().'.'.self::IMAGES[$mime];
        Storage::disk('local')->put($path, (string) file_get_contents($receipt->getRealPath()));
        try {
            $id = DB::table('lypay_requests')->insertGetId([
                'reference' => $this->newReference(), 'user_id' => $userId, 'open_user_id' => $userId, 'plan_id' => $plan->id,
                'amount_minor' => (int) $plan->price_minor, 'receipt_path' => $path, 'receipt_mime' => $mime, 'receipt_hash' => $hash,
                // The same picture sent before is flagged for the owner, not refused.
                'duplicate_of' => DB::table('lypay_requests')->where('receipt_hash', $hash)->orderBy('id')->value('id'),
                'status' => 'sent', 'created_at' => now(), 'updated_at' => now(),
            ]);
        } catch (UniqueConstraintViolationException $exception) {
            Storage::disk('local')->delete($path);
            throw $exception;
        }

        return DB::table('lypay_requests')->find($id);
    }

    public function openRequest(int $userId): ?object
    {
        return DB::table('lypay_requests')->where('open_user_id', $userId)->first();
    }

    public function latest(int $userId): ?object
    {
        return DB::table('lypay_requests')->where('user_id', $userId)->orderByDesc('id')->first();
    }

    /** Grants the plan once. Returns false when the request was already decided. */
    public function approve(int $id, int $reviewerId): bool
    {
        return DB::transaction(function () use ($id, $reviewerId) {
            $row = DB::table('lypay_requests')->where('id', $id)->lockForUpdate()->first();
            if (! $row || $row->status !== 'sent') {
                return false;
            }
            $plan = DB::table('plans')->where('id', $row->plan_id)->first();
            $subscriptionId = $this->wallet->grant((int) $row->user_id, $plan, 'lypay', 'lypay:'.$row->reference, $reviewerId);
            DB::table('lypay_requests')->where('id', $id)->update([
                'status' => 'approved', 'open_user_id' => null, 'reviewed_by' => $reviewerId, 'reviewed_at' => now(),
                'subscription_id' => $subscriptionId, 'updated_at' => now(),
            ]);

            return true;
        });
    }

    public function reject(int $id, int $reviewerId, string $reason): bool
    {
        $rejected = DB::table('lypay_requests')->where('id', $id)->where('status', 'sent')->update([
            'status' => 'rejected', 'open_user_id' => null, 'reject_reason' => mb_substr($reason, 0, 200),
            'reviewed_by' => $reviewerId, 'reviewed_at' => now(), 'updated_at' => now(),
        ]) === 1;
        if ($rejected) {
            $userId = (int) DB::table('lypay_requests')->where('id', $id)->value('user_id');
            $note = mb_substr($reason, 0, 120);
            app(PushNotifier::class)->notify($userId, [
                'ar' => ['ما قبلناش التحويل', $note],
                'en' => ['Transfer not accepted', $note],
            ], ['screen' => 'wallet']);
        }

        return $rejected;
    }

    /** @return array<string, mixed>|null */
    public function present(?object $row): ?array
    {
        if (! $row) {
            return null;
        }
        $plan = DB::table('plans')->where('id', $row->plan_id)->first();

        return [
            'reference' => $row->reference, 'status' => $row->status, 'amount_minor' => (int) $row->amount_minor,
            'plan_code' => $plan->code ?? null, 'plan_name_ar' => $plan->name_ar ?? null, 'plan_name_en' => $plan->name_en ?? null,
            'reject_reason' => $row->reject_reason, 'created_at' => $row->created_at ? Carbon::parse($row->created_at)->toIso8601String() : null,
        ];
    }

    private function newReference(): string
    {
        $alphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
        do {
            $reference = 'LP';
            for ($i = 0; $i < 8; $i++) {
                $reference .= $alphabet[random_int(0, strlen($alphabet) - 1)];
            }
        } while (DB::table('lypay_requests')->where('reference', $reference)->exists());

        return $reference;
    }
}
