<?php

namespace App\Domains\Billing;

use App\Domains\Notifications\PushNotifier;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * "Invite a friend": every customer has a short code. A new customer can enter a
 * friend's code in their first days. From then on, for a few months, the inviter earns
 * a small share (1% by default) of every real payment that friend makes, credited as
 * dinars with a line per friend. Earning only on real payments (not on sign-up) keeps
 * fake accounts from farming anything, and the owner never pays more than a slice of
 * money that actually came in.
 *
 * On top of that, inviting spreads the app with free extra messages: the friend gets a
 * welcome gift on joining, and the inviter gets theirs once the friend really chats (a
 * capped number of friends a month). Extra messages are only spent after the free daily
 * quota runs out, and free customers only reach free models, so they cost nothing.
 */
final class Referrals
{
    public const BONUS_PLAN = 'referral_bonus';

    /** Sources that are real money in; owner grants and gifts never trigger a reward. */
    public const PAID_SOURCES = ['card', 'moamalat', 'lypay'];

    public const JOIN_WINDOW_DAYS = 14;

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

    public static function percentBasisPoints(): int
    {
        return max(0, min(5000, (int) round((float) config('chatflex.referral.percent', 1) * 100)));
    }

    public static function friendMessages(): int
    {
        return max(0, min(1000, (int) config('chatflex.referral.friend_messages', 10)));
    }

    public static function inviterMessages(): int
    {
        return max(0, min(1000, (int) config('chatflex.referral.inviter_messages', 20)));
    }

    public static function months(): int
    {
        return max(1, (int) config('chatflex.referral.months', 3));
    }

    /** @return array<string, mixed> */
    public function summary(int $userId): array
    {
        $joined = DB::table('referrals')->where('referred_id', $userId)->first(['status']);
        $earnings = DB::table('referral_earnings as e')->join('users as u', 'u.id', '=', 'e.referred_id')
            ->where('e.referrer_id', $userId)
            ->groupBy('e.referred_id', 'u.name')
            ->orderByDesc(DB::raw('max(e.id)'))
            ->limit(100)
            ->get(['e.referred_id', 'u.name', DB::raw('count(*) as payments'), DB::raw('sum(e.amount_minor) as amount_minor')]);
        $friends = DB::table('referrals')->where('referrer_id', $userId)->get(['referred_id', 'created_at'])->keyBy('referred_id');

        $code = $this->codeFor($userId);

        return [
            'code' => $code,
            'share_url' => url('/i/'.$code),
            'bonus_messages' => (int) DB::table('users')->where('id', $userId)->value('bonus_messages'),
            'friend_messages' => self::friendMessages(),
            'inviter_messages' => self::inviterMessages(),
            'activated' => DB::table('referrals')->where('referrer_id', $userId)->whereNotNull('activated_at')->count(),
            'messages_earned' => (int) DB::table('referrals')->where('referrer_id', $userId)->sum('inviter_bonus'),
            'invited' => $friends->count(),
            'rewarded' => $earnings->count(),
            'percent' => self::percentBasisPoints() / 100,
            'months' => self::months(),
            'currency' => 'LYD',
            'earned_minor' => (int) DB::table('referral_earnings')->where('referrer_id', $userId)->sum('amount_minor'),
            'pending_minor' => (int) DB::table('referral_earnings')->where('referrer_id', $userId)->where('status', 'pending')->sum('amount_minor'),
            // One line per friend: who brought it, how many payments, how much.
            'earnings' => $earnings->map(fn ($row) => [
                'friend' => $this->shortName((string) $row->name),
                'payments' => (int) $row->payments,
                'amount_minor' => (int) $row->amount_minor,
                'until' => isset($friends[$row->referred_id])
                    ? Carbon::parse($friends[$row->referred_id]->created_at)->addMonths(self::months())->toDateString() : null,
            ])->all(),
            'joined_with_code' => $joined !== null,
            'can_enter_code' => $joined === null && $this->canJoin($userId),
        ];
    }

    /** «أيوب ب.»: enough for the inviter to know who it was, without the full name. */
    private function shortName(string $name): string
    {
        $parts = preg_split('/\s+/u', trim($name)) ?: [];
        $first = $parts[0] ?? '';
        if ($first === '') {
            return 'صاحبك';
        }
        // A family name's article is skipped: «المصراتي» shows as «م.».
        $family = preg_replace('/^ال(?=\X{2})/u', '', (string) end($parts)) ?? '';
        $last = count($parts) > 1 ? ' '.mb_substr($family, 0, 1).'.' : '';

        return mb_substr($first, 0, 24).$last;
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
        $gift = self::friendMessages();
        try {
            DB::transaction(function () use ($referrer, $userId, $gift) {
                DB::table('referrals')->insert([
                    'referrer_id' => $referrer, 'referred_id' => $userId, 'status' => 'pending',
                    'friend_bonus' => $gift, 'created_at' => now(), 'updated_at' => now(),
                ]);
                if ($gift > 0) {
                    DB::table('users')->where('id', $userId)->increment('bonus_messages', $gift);
                }
            });
        } catch (UniqueConstraintViolationException) {
            return 'referral_used';
        }

        return null;
    }

    /**
     * After a friend's first real reply, the inviter gets their extra messages (once per friend,
     * a capped number of friends a month). Cheap when there is nothing to do.
     */
    public function activateIfDue(int $userId): void
    {
        $referral = DB::table('referrals')->where('referred_id', $userId)->whereNull('activated_at')->first(['id', 'referrer_id']);
        if (! $referral) {
            return;
        }
        $rewardedThisMonth = DB::table('referrals')->where('referrer_id', $referral->referrer_id)
            ->where('inviter_bonus', '>', 0)->where('activated_at', '>=', now()->subDays(30))->count();
        $gift = $rewardedThisMonth < max(0, (int) config('chatflex.referral.monthly_rewarded_friends', 30)) ? self::inviterMessages() : 0;
        $claimed = DB::transaction(function () use ($referral, $gift) {
            $updated = DB::table('referrals')->where('id', $referral->id)->whereNull('activated_at')
                ->update(['activated_at' => now(), 'inviter_bonus' => $gift, 'updated_at' => now()]);
            if ($updated === 1 && $gift > 0) {
                DB::table('users')->where('id', $referral->referrer_id)->increment('bonus_messages', $gift);
            }

            return $updated === 1;
        });
        if (! $claimed || $gift === 0) {
            return;
        }
        $friend = $this->shortName((string) DB::table('users')->where('id', $userId)->value('name'));
        app(PushNotifier::class)->notify((int) $referral->referrer_id, [
            'ar' => ['ربحت رسايل مجانية 🎁', "{$friend} دخل بدعوتك وبدا يدردش. زدناك {$gift} رسالة."],
            'en' => ['Free messages for you 🎁', "{$friend} joined with your invite. You got {$gift} extra messages."],
        ], ['screen' => 'invite']);
    }

    /**
     * The inviter's share of a friend's real payment, during the friend's first months.
     * Must run inside the grant transaction.
     */
    public function rewardIfDue(Wallet $wallet, int $userId, string $source, ?int $subscriptionId = null, int $paidMinor = 0): void
    {
        if (! in_array($source, self::PAID_SOURCES, true) || $subscriptionId === null || $paidMinor <= 0) {
            return;
        }
        $referral = DB::table('referrals')->where('referred_id', $userId)->lockForUpdate()->first();
        if (! $referral || Carbon::parse($referral->created_at)->addMonths(self::months())->isPast()) {
            return;
        }
        $percent = self::percentBasisPoints();
        $amount = intdiv($paidMinor * $percent, 10000);
        if ($amount <= 0) {
            return;
        }
        DB::table('referral_earnings')->insertOrIgnore([
            'referral_id' => $referral->id, 'referrer_id' => $referral->referrer_id, 'referred_id' => $userId,
            'subscription_id' => $subscriptionId, 'payment_minor' => $paidMinor, 'amount_minor' => $amount,
            'percent_bp' => $percent, 'currency' => 'LYD', 'status' => 'pending', 'created_at' => now(), 'updated_at' => now(),
        ]);
        if ($referral->status !== 'rewarded') {
            DB::table('referrals')->where('id', $referral->id)->update(['status' => 'rewarded', 'rewarded_at' => now(), 'updated_at' => now()]);
        }
        $friend = $this->shortName((string) DB::table('users')->where('id', $userId)->value('name'));
        $dinars = number_format($amount / Wallet::LYD_MINOR_UNIT, 3);
        app(PushNotifier::class)->notify((int) $referral->referrer_id, [
            'ar' => ['ربحت من دعوتك 💸', "{$friend} اشترك، وتسجّلك {$dinars} دينار."],
            'en' => ['You earned from an invite 💸', "{$friend} subscribed: {$dinars} LYD is yours."],
        ], ['screen' => 'invite']);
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
