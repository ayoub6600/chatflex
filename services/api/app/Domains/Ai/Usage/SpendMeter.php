<?php

namespace App\Domains\Ai\Usage;

use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Throwable;

/**
 * Counts every paid (and free) AI call per day and estimates what it cost from the
 * published prices in config/chatflex.php (spend.prices). Never breaks a reply.
 */
final class SpendMeter
{
    public static function text(string $provider, string $model, ?int $input, ?int $output, ?int $cached = null): void
    {
        $input = max(0, (int) $input);
        $output = max(0, (int) $output);
        $cached = min($input, max(0, (int) $cached));
        $price = config("chatflex.spend.prices.{$model}") ?? config("chatflex.spend.prices.{$provider}") ?? [0, 0, 0];
        // DeepSeek charges half outside its busy hours.
        $factor = $provider === 'deepseek' && ! self::deepSeekPeak(now('UTC')) ? 0.5 : 1.0;
        $cost = (($input - $cached) * $price[0] + $cached * $price[1] + $output * $price[2]) * $factor;
        self::add($provider, $model, ['requests' => 1, 'input_tokens' => $input, 'cached_tokens' => $cached, 'output_tokens' => $output], (int) round($cost));
    }

    /** One drawn picture; Gemini bills by tokens, Pollinations is free. */
    public static function image(string $provider, string $model, ?int $input = null, ?int $output = null): void
    {
        $cost = 0;
        if ($provider === 'gemini') {
            [$in, $out] = config('chatflex.spend.prices.gemini_image', [0.5, 60]);
            $cost = $output === null
                ? (int) round((float) config('chatflex.spend.gemini_image_fallback_usd', 0.067) * 1_000_000)
                : (int) round((int) $input * $in + $output * $out);
        }
        self::add($provider, $model, ['requests' => 1, 'images' => 1, 'input_tokens' => max(0, (int) $input), 'output_tokens' => max(0, (int) $output)], $cost);
    }

    /** DeepSeek's peak: 01:00–04:00 and 06:00–10:00 UTC, Monday to Friday. */
    public static function deepSeekPeak(Carbon $at): bool
    {
        $hour = $at->hour;

        return ! $at->isWeekend() && (($hour >= 1 && $hour < 4) || ($hour >= 6 && $hour < 10));
    }

    /** @param  array<string, int>  $counts */
    private static function add(string $provider, string $model, array $counts, int $costMicros): void
    {
        try {
            $key = ['day' => now('UTC')->toDateString(), 'provider' => mb_substr($provider, 0, 32), 'model' => mb_substr($model, 0, 96)];
            DB::table('ai_spend_daily')->insertOrIgnore($key);
            $update = ['cost_micros' => DB::raw('cost_micros + '.max(0, $costMicros))];
            foreach ($counts as $column => $value) {
                $update[$column] = DB::raw("{$column} + ".max(0, (int) $value));
            }
            DB::table('ai_spend_daily')->where($key)->update($update);
        } catch (Throwable $exception) {
            Log::warning('AI spend not recorded', ['error' => mb_substr($exception->getMessage(), 0, 200)]);
        }
    }
}
