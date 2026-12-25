<?php

namespace App\Http\Controllers\Console;

use App\Domains\Ai\Search\ImageMaker;
use App\Domains\Monitoring\DeepSeekBudget;
use App\Domains\NanoLibo\Fal;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * «المصاريف»: what the paid AI services cost, and whether a wallet needs topping up.
 *
 * DeepSeek is a prepaid wallet: its balance comes from DeepSeek itself, the spend is our own
 * estimate from counted tokens. Nano Banana (Gemini) has no wallet; Google bills each picture
 * to the card, so only our own count and an optional monthly ceiling are shown.
 */
class SpendController extends ConsoleController
{
    public function __invoke(): JsonResponse
    {
        return $this->json(['data' => ['deepseek' => $this->deepseek(), 'images' => $this->images()]]);
    }

    /** @return array<string, mixed> */
    private function deepseek(): array
    {
        $tokens = fn ($since) => DB::table('conversation_requests')->where('provider', 'deepseek')->where('created_at', '>=', $since)
            ->selectRaw('COUNT(*) AS replies, COALESCE(SUM(input_tokens), 0) AS input, COALESCE(SUM(output_tokens), 0) AS output')->first();
        $cost = fn ($row) => round(((int) $row->input * (float) config('chatflex.deepseek.input_per_million')
            + (int) $row->output * (float) config('chatflex.deepseek.output_per_million')) / 1_000_000, 4);
        $today = $tokens(now()->startOfDay());
        $week = $tokens(now()->subDays(7));
        $month = $tokens(now()->subDays(30));
        $balance = $this->deepseekBalance();
        $perDay = $cost($week) / 7;
        $daysLeft = $balance['usd'] !== null && $perDay > 0 ? (int) floor($balance['usd'] / $perDay) : null;
        $low = $balance['usd'] !== null && ($balance['available'] === false || $balance['usd'] < (float) config('chatflex.deepseek.low_balance_usd')
            || ($daysLeft !== null && $daysLeft < 7));

        return [
            'configured' => filled(config('chatflex.deepseek.api_key')),
            'balance_usd' => $balance['usd'],
            'balance_currency' => $balance['currency'],
            'available' => $balance['available'],
            'today' => ['replies' => (int) $today->replies, 'tokens' => (int) $today->input + (int) $today->output, 'usd' => $cost($today)],
            'month' => ['replies' => (int) $month->replies, 'tokens' => (int) $month->input + (int) $month->output, 'usd' => $cost($month)],
            // Every DeepSeek call today (chat, visitors, study, files…) against the daily ceiling (null = none).
            'daily_limit_usd' => DeepSeekBudget::dailyUsd() > 0 ? DeepSeekBudget::dailyUsd() : null,
            'spent_today_usd' => round(DeepSeekBudget::spentToday(), 4),
            'usd_per_day' => round($perDay, 4),
            'days_left' => $daysLeft,
            // 'top_up' | 'ok' | 'unknown' (no key, or DeepSeek did not answer)
            'advice' => $balance['usd'] === null ? 'unknown' : ($low ? 'top_up' : 'ok'),
            'top_up_url' => 'https://platform.deepseek.com/top_up',
        ];
    }

    /** @return array{usd: float|null, currency: string|null, available: bool|null} */
    private function deepseekBalance(): array
    {
        $key = trim((string) config('chatflex.deepseek.api_key', ''));
        $none = ['usd' => null, 'currency' => null, 'available' => null];
        if ($key === '') {
            return $none;
        }

        return Cache::remember('console:deepseek-balance', 300, function () use ($key, $none) {
            try {
                $response = Http::withToken($key)->acceptJson()->connectTimeout(5)->timeout(10)->get('https://api.deepseek.com/user/balance');
            } catch (Throwable) {
                return $none;
            }
            $infos = collect((array) $response->json('balance_infos', []));
            $info = $infos->firstWhere('currency', 'USD') ?? $infos->first();
            if (! $response->successful() || ! is_array($info)) {
                return $none;
            }

            return ['usd' => (float) ($info['total_balance'] ?? 0), 'currency' => (string) ($info['currency'] ?? 'USD'), 'available' => (bool) $response->json('is_available', true)];
        });
    }

    /** @return array<string, mixed> */
    private function images(): array
    {
        $rows = fn ($since) => DB::table('image_draws')->where('created_at', '>=', $since)
            ->selectRaw('provider, COUNT(*) AS pictures, COALESCE(SUM(cost_usd), 0) AS usd')->groupBy('provider')->get()->keyBy('provider');
        $today = $rows(now()->startOfDay());
        $month = $rows(now()->startOfMonth());
        $providers = [];
        foreach (['nano_libo', 'cloudflare', 'gemini', 'pollinations', 'nano_libo_fal', 'nano_libo_eval'] as $provider) {
            $providers[] = [
                'provider' => $provider,
                'ready' => match ($provider) {
                    'nano_libo' => filled(config('chatflex.images.nano_libo.url')),
                    'nano_libo_fal' => ImageMaker::nanoLiboFalReady(),
                    'nano_libo_eval' => Fal::ready(),
                    'cloudflare' => ImageMaker::cloudflareReady(),
                    'gemini' => (bool) config('chatflex.images.gemini') && filled(config('chatflex.speech.gemini.key')),
                    default => true,
                },
                'today' => (int) ($today[$provider]->pictures ?? 0),
                'month' => (int) ($month[$provider]->pictures ?? 0),
                'month_usd' => round((float) ($month[$provider]->usd ?? 0), 3),
            ];
        }
        $budget = (float) config('chatflex.images.gemini_monthly_budget_usd', 0);
        $gemini = (float) ($month['gemini']->usd ?? 0);

        return [
            'providers' => $providers,
            // Cloudflare's free day (UTC): pictures drawn, the limit we set, and whether it stopped (limit or 429).
            'cloudflare' => ImageMaker::cloudflareToday(),
            'gemini_budget_usd' => $budget > 0 ? $budget : null,
            // Nano Banana has no wallet: 'near_budget' means this month's pictures are close to the ceiling.
            'gemini_advice' => $budget > 0 && $gemini >= 0.8 * $budget ? 'near_budget' : 'ok',
            'gemini_billing_url' => 'https://aistudio.google.com/usage',
        ];
    }
}
