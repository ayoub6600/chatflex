<?php

namespace App\Domains\Monitoring;

use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Throwable;

/**
 * What DeepSeek cost today (UTC), counted from the tokens of every call: chat, visitors, study,
 * files, background tasks and the dictation fix. Past the daily ceiling, visitors and free
 * accounts are answered by the free models until tomorrow; subscribers already paid and go on.
 */
final class DeepSeekBudget
{
    /** USD per million tokens of the stronger model (peak price, so the estimate errs high). */
    private const PRO = [1.32, 3.96];

    public static function dailyUsd(): float
    {
        return max(0.0, (float) config('chatflex.deepseek.daily_usd', 5));
    }

    public static function spentToday(): float
    {
        try {
            return ((int) Cache::get(self::key(), 0)) / 1_000_000;
        } catch (Throwable) {
            return 0.0;
        }
    }

    /** False once today's ceiling is reached (0 = no ceiling). */
    public static function openToUnpaid(): bool
    {
        return self::dailyUsd() <= 0 || self::spentToday() < self::dailyUsd();
    }

    public static function record(string $model, ?int $input, ?int $output): void
    {
        try {
            [$in, $out] = str_contains($model, 'pro') ? self::PRO
                : [(float) config('chatflex.deepseek.input_per_million', 0.3), (float) config('chatflex.deepseek.output_per_million', 1.2)];
            // Dollars per million tokens = millionths of a dollar per token.
            $micro = (int) ceil(max(0, (int) $input) * $in + max(0, (int) $output) * $out);
            if ($micro === 0) {
                return;
            }
            Cache::add(self::key(), 0, now()->addDays(2));
            $after = (int) Cache::increment(self::key(), $micro);
            $ceiling = (int) round(self::dailyUsd() * 1_000_000);
            if ($ceiling <= 0) {
                return;
            }
            foreach ([80, 100] as $percent) {
                $mark = intdiv($ceiling * $percent, 100);
                if ($after >= $mark && $after - $micro < $mark) {
                    self::tell($percent);
                }
            }
        } catch (Throwable) {
            // Counting must never break the reply it counts.
        }
    }

    /** An account with messages left in an active plan. */
    public static function hasPlan(int $userId): bool
    {
        return DB::table('subscriptions')->where('user_id', $userId)->where('ends_at', '>', now())->where('units_remaining', '>', 0)->exists();
    }

    private static function tell(int $percent): void
    {
        $limit = number_format(self::dailyUsd(), 2);
        OwnerAlerts::send('deepseek-'.$percent, $percent >= 100
            ? ['ar' => ['DeepSeek وصل حد اليوم 💸', "صرفنا \${$limit} اليوم. المجاني يجاوبوه الموديلات المجانية لين بكرة، والمشتركين ماشيين عادي."],
                'en' => ['DeepSeek hit today\'s ceiling 💸', "\${$limit} spent today. Free accounts use the free models until tomorrow; subscribers go on."]]
            : ['ar' => ['DeepSeek قرّب من حد اليوم', "صرفنا {$percent}% من \${$limit} متاع اليوم."],
                'en' => ['DeepSeek is near today\'s ceiling', "{$percent}% of today's \${$limit} is spent."]]);
    }

    private static function key(): string
    {
        return 'deepseek-micro-usd:'.now('UTC')->toDateString();
    }
}
