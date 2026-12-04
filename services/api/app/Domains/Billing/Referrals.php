<?php

namespace App\Domains\Billing;

use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * "Invite a friend": every customer has a short code. A new customer can enter a
 * friend's code in their first days; when they make their first real payment, both
 * of them get the gift plan. Rewarding on payment (not on sign-up) keeps fake
 * accounts from farming free messages.
 */
final class Referrals
{
    public const BONUS_PLAN = 'referral_bonus';

    /** Sources that are real money in; owner grants and gifts never trigger a reward. */
    public const PAID_SOURCES = ['card', 'moamalat', 'lypay'];

    public const JOIN_WINDOW_DAYS = 14;

    /** The gift plan's first values; the owner can change them in the console once it exists. */
    public const GIFT_MESSAGES = 50;

    public const GIFT_DAYS = 30;

    private const ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

    public function codeFor(int $userId): string
    {
        $existing = DB::table('users')->where('id', $userId)->value('referral_code');
        if (is_string($existing) && $existing !== '') {
            return $existing;
        }
        for ($attempt = 0; $attempt < 5; $attempt++) {
            $code = 'CF'.$this->randomCode(6);
            try {
                $updated = DB::table('users')->where('id', $userId)->whereNull('referral_code')->update(['referral_code' => $code]);
            } catch (UniqueConstraintViolationException) {
                continue;
            }
            if ($updated === 1) {
                return $code;
            }

            return (string) DB::table('users')->where('id', $userId)->value('referral_code');
        }
        throw new \RuntimeException('Could not create a referral code.');
    }

    /** @return array<string, mixed> */
    public function summary(int $userId): array
    {
        $bonus = DB::table('plans')->where('code', self::BONUS_PLAN)->first(['message_units', 'period_days'])
            ?? (object) ['message_units' => self::GIFT_MESSAGES, 'period_days' => self::GIFT_DAYS];
        $joined = DB::table('referrals')->where('referred_id', $userId)->first(['status']);

        return [
            'code' => $this->codeFor($userId),
            'invited' => DB::table('referrals')->where('referrer_id', $userId)->count(),
            'rewarded' => DB::table('referrals')->where('referrer_id', $userId)->where('status', 'rewarded')->count(),
            'gift_messages' => (int) ($bonus->message_units ?? 0),
            'gift_days' => (int) ($bonus->period_days ?? 0),
            'joined_with_code' => $joined !== null,
            'can_enter_code' => $joined === null && $this->canJoin($userId),
        ];
    }

    /** Links a new customer to the friend who invited them. Returns an error code or null. */
    public function join(int $userId, string $code): ?string
    {
        $code = strtoupper(preg_replace('/[\s\-]/u', '', $code) ?? '');
        $referrer = DB::table('users')->where('referral_code', $code)->value('id');
        if ($referrer === null) {
            return 'referral_unknown';
        }
        if ((int) $referrer === $userId) {
            return 'referral_self';
        }
        if (! $this->canJoin($userId)) {
            return 'referral_closed';
        }
        try {
            DB::table('referrals')->insert([
                'referrer_id' => $referrer, 'referred_id' => $userId, 'status' => 'pending',
                'created_at' => now(), 'updated_at' => now(),
            ]);
        } catch (UniqueConstraintViolationException) {
            return 'referral_used';
        }

        return null;
    }

    /** Grants both gifts on the friend's first payment. Must run inside the grant transaction. */
    public function rewardIfDue(Wallet $wallet, int $userId, string $source): void
    {
        if (! in_array($source, self::PAID_SOURCES, true)) {
            return;
        }
        $referral = DB::table('referrals')->where('referred_id', $userId)->where('status', 'pending')->lockForUpdate()->first();
        if (! $referral) {
            return;
        }
        $plan = $this->giftPlan();
        DB::table('referrals')->where('id', $referral->id)->update(['status' => 'rewarded', 'rewarded_at' => now(), 'updated_at' => now()]);
        $wallet->grant((int) $referral->referrer_id, $plan, 'referral', 'referral:'.$referral->id, null);
        $wallet->grant($userId, $plan, 'referral', 'referral:'.$referral->id, null);
    }

    /** The never-sold gift plan, created the first time a gift is given. */
    private function giftPlan(): object
    {
        DB::table('plans')->insertOrIgnore([
            'code' => self::BONUS_PLAN, 'name_ar' => 'هدية دعوة صاحب', 'name_en' => 'Invite a friend gift',
            'price_minor' => 0, 'currency' => 'LYD', 'period_days' => self::GIFT_DAYS, 'message_units' => self::GIFT_MESSAGES,
            'active' => false, 'created_at' => now(), 'updated_at' => now(),
        ]);

        return DB::table('plans')->where('code', self::BONUS_PLAN)->first();
    }

    private function canJoin(int $userId): bool
    {
        $created = DB::table('users')->where('id', $userId)->value('created_at');
        $recent = $created !== null && Carbon::parse($created)->gt(now()->subDays(self::JOIN_WINDOW_DAYS));
        $paid = DB::table('subscriptions')->where('user_id', $userId)->whereIn('source', self::PAID_SOURCES)->exists();

        return $recent && ! $paid;
    }

    private function randomCode(int $length): string
    {
        $code = '';
        for ($index = 0; $index < $length; $index++) {
            $code .= self::ALPHABET[random_int(0, strlen(self::ALPHABET) - 1)];
        }

        return $code;
    }
}
