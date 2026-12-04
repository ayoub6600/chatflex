<?php

namespace App\Domains\Ai\Speech;

use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Models\User;
use Illuminate\Support\Facades\DB;

/**
 * Free accounts get a few minutes of voice conversation a day; subscribers and
 * the owner are not limited here. Talk time is estimated from the words both
 * sides said, so it works with the phone's voice and the server's voice alike.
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
        if ($user->is_admin) {
            return false;
        }

        return ! DB::table('subscriptions')->where('user_id', $user->id)->where('ends_at', '>', now())->exists();
    }

    public function used(User $user): int
    {
        return (int) DB::table('voice_usage_daily')->where('user_id', $user->id)->where('day', now('UTC')->toDateString())->value('seconds');
    }

    /** Null when the account has no voice limit. */
    public function secondsLeft(User $user): ?int
    {
        return $this->limited($user) ? max(0, $this->freeSeconds() - $this->used($user)) : null;
    }

    /** @throws AiAdmissionDenied when a free account has used today's voice time */
    public function admit(User $user): void
    {
        if ($this->secondsLeft($user) === 0) {
            throw new AiAdmissionDenied('voice_limit', 402);
        }
    }

    public function record(User $user, string $heard, string $spoken): void
    {
        if (! $this->limited($user)) {
            return;
        }
        $seconds = (int) ceil((mb_strlen(trim($heard)) + mb_strlen(trim($spoken))) / self::CHARACTERS_PER_SECOND);
        if ($seconds <= 0) {
            return;
        }
        $day = now('UTC')->toDateString();
        DB::table('voice_usage_daily')->insertOrIgnore(['user_id' => $user->id, 'day' => $day, 'seconds' => 0]);
        DB::table('voice_usage_daily')->where('user_id', $user->id)->where('day', $day)->increment('seconds', $seconds);
    }

    /** @return array{limited: bool, seconds_left: int|null, free_seconds: int} */
    public function summary(User $user): array
    {
        return ['limited' => $this->limited($user), 'seconds_left' => $this->secondsLeft($user), 'free_seconds' => $this->freeSeconds()];
    }
}
