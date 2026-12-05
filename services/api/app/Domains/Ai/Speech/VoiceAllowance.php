<?php

namespace App\Domains\Ai\Speech;

use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Models\User;
use Illuminate\Support\Facades\DB;

/**
 * Voice conversation time. Every account gets a few free minutes a day; after
 * that it uses the voice minutes of its active subscriptions, earliest-ending
 * first. The owner is never limited. Talk time is estimated from the words
 * both sides said, so it works with the phone's voice and the server's alike.
 *
 * Plan minutes are read by the fast GPU voice ("premium"); free minutes, and a
 * subscriber whose plan minutes ran out, use the free CPU servers ("standard").
 * A subscriber is never cut off, only moved to the standard voice; an account
 * with no plan stops when its free minutes are used up.
 */
final class VoiceAllowance
{
    /** Roughly how many characters of Arabic speech fit in one second. */
    public const CHARACTERS_PER_SECOND = 14;

    public function freeSeconds(): int
    {
        return max(0, (int) config('chatflex.speech.free_voice_seconds', 180));
    }

    public function limited(User $user): bool
    {
        return ! $user->is_admin;
    }

    public function freeSecondsLeft(User $user): int
    {
        $used = (int) DB::table('voice_usage_daily')->where('user_id', $user->id)->where('day', now('UTC')->toDateString())->value('seconds');

        return max(0, $this->freeSeconds() - $used);
    }

    public function paidSecondsLeft(User $user): int
    {
        return (int) DB::table('subscriptions')->where('user_id', $user->id)->where('ends_at', '>', now())->sum('voice_seconds_remaining');
    }

    public function subscribed(User $user): bool
    {
        return DB::table('subscriptions')->where('user_id', $user->id)->where('ends_at', '>', now())->exists();
    }

    /** 'premium' (GPU) or 'standard' (the free CPU servers). */
    public function tier(User $user): string
    {
        return ! $this->limited($user) || $this->paidSecondsLeft($user) > 0 ? 'premium' : 'standard';
    }

    /** No free minutes left and no plan to fall back on. */
    public function blocked(User $user): bool
    {
        return $this->limited($user) && $this->secondsLeft($user) === 0 && ! $this->subscribed($user);
    }

    /** Null when the account has no voice limit. */
    public function secondsLeft(User $user): ?int
    {
        return $this->limited($user) ? $this->freeSecondsLeft($user) + $this->paidSecondsLeft($user) : null;
    }

    /** @throws AiAdmissionDenied when the free minutes are used up and there is no plan */
    public function admit(User $user): void
    {
        if ($this->blocked($user)) {
            throw new AiAdmissionDenied('voice_limit', 402);
        }
    }

    public function record(User $user, string $heard, string $spoken): void
    {
        if (! $this->limited($user)) {
            return;
        }
        $this->recordSeconds($user, (int) ceil((mb_strlen(trim($heard)) + mb_strlen(trim($spoken))) / self::CHARACTERS_PER_SECOND));
    }

    /** Talk time measured directly (a live call): free minutes first, then plan minutes. */
    public function recordSeconds(User $user, int $seconds): void
    {
        if (! $this->limited($user) || $seconds <= 0) {
            return;
        }
        DB::transaction(function () use ($user, $seconds) {
            $day = now('UTC')->toDateString();
            DB::table('voice_usage_daily')->insertOrIgnore(['user_id' => $user->id, 'day' => $day, 'seconds' => 0]);
            $usage = DB::table('voice_usage_daily')->where('user_id', $user->id)->where('day', $day)->lockForUpdate()->first();
            $free = min($seconds, max(0, $this->freeSeconds() - (int) $usage->seconds));
            DB::table('voice_usage_daily')->where('user_id', $user->id)->where('day', $day)->increment('seconds', $seconds);
            $owed = $seconds - $free;
            $subscriptions = DB::table('subscriptions')->where('user_id', $user->id)->where('ends_at', '>', now())
                ->where('voice_seconds_remaining', '>', 0)->orderBy('ends_at')->orderBy('id')->lockForUpdate()->get(['id', 'voice_seconds_remaining']);
            foreach ($subscriptions as $subscription) {
                if ($owed <= 0) {
                    break;
                }
                $take = min($owed, (int) $subscription->voice_seconds_remaining);
                DB::table('subscriptions')->where('id', $subscription->id)->decrement('voice_seconds_remaining', $take, ['updated_at' => now()]);
                $owed -= $take;
            }
        });
    }

    /** @return array{limited: bool, seconds_left: int|null, free_seconds: int, free_seconds_left: int|null, plan_seconds_left: int|null, blocked: bool, tier: string, reduced: bool} */
    public function summary(User $user): array
    {
        $limited = $this->limited($user);
        $tier = $this->tier($user);

        return [
            'blocked' => $this->blocked($user), 'tier' => $tier,
            // A subscriber who used up the plan's voice minutes and now hears the standard voice.
            'reduced' => $limited && $tier === 'standard' && $this->subscribed($user),
            'limited' => $limited, 'seconds_left' => $this->secondsLeft($user), 'free_seconds' => $this->freeSeconds(),
            'free_seconds_left' => $limited ? $this->freeSecondsLeft($user) : null,
            'plan_seconds_left' => $limited ? $this->paidSecondsLeft($user) : null,
        ];
    }
}
