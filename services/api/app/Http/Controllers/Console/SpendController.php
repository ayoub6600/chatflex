<?php

namespace App\Http\Controllers\Console;

use App\Domains\Ai\Usage\DeepSeekBalance;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** «استهلاك الذكاء»: what DeepSeek and the picture services cost, and whether to top up. */
class SpendController extends ConsoleController
{
    public function show(Request $request): JsonResponse
    {
        $today = now('UTC')->startOfDay();
        $rows = DB::table('ai_spend_daily')->where('day', '>=', $today->copy()->subDays(29)->toDateString())->get();
        $sum = fn (callable $where, string $column = 'cost_micros') => (int) $rows->filter($where)->sum($column);
        $since = fn (int $days) => fn ($row) => $row->day >= $today->copy()->subDays($days - 1)->toDateString();
        $provider = fn (string $name, callable $when) => fn ($row) => $row->provider === $name && $when($row);
        $usd = fn (int $micros) => round($micros / 1_000_000, 4);
        $monthStart = $today->copy()->startOfMonth()->toDateString();
        $thisMonth = fn ($row) => $row->day >= $monthStart;

        // DeepSeek: wallet, spend and an estimate of the days left at last week's pace.
        $balance = DeepSeekBalance::fetch($request->boolean('fresh'));
        $week = $sum($provider('deepseek', $since(7)));
        $perDay = $week / 7 / 1_000_000;
        $low = (float) config('chatflex.spend.deepseek_low_usd', 1);
        $deepseek = [
            'configured' => trim((string) config('chatflex.deepseek.api_key', '')) !== '',
            'balance' => $balance,
            'today_usd' => $usd($sum($provider('deepseek', $since(1)))),
            'week_usd' => $usd($week),
            'month_usd' => $usd($sum($provider('deepseek', $thisMonth))),
            'requests_today' => $sum($provider('deepseek', $since(1)), 'requests'),
            'tokens_today' => $sum($provider('deepseek', $since(1)), 'input_tokens') + $sum($provider('deepseek', $since(1)), 'output_tokens'),
            'avg_day_usd' => round($perDay, 4),
            'days_left' => $balance !== null && $perDay > 0 ? (int) floor($balance['total'] / $perDay) : null,
            'low_usd' => $low,
            'needs_top_up' => $balance !== null && ($balance['total'] < $low || ! $balance['available']
                || ($perDay > 0 && $balance['total'] / $perDay < 7)),
            'top_up_url' => 'https://platform.deepseek.com/top_up',
        ];

        // Nano Banana (Gemini pictures): Google has no balance API, so we show our own count.
        $budget = (float) config('chatflex.spend.gemini_monthly_budget_usd', 0);
        $geminiMonth = $sum($provider('gemini', $thisMonth));
        $images = [
            'gemini_enabled' => (bool) config('chatflex.images.gemini'),
            'gemini_model' => (string) config('chatflex.images.gemini_model'),
            'gemini_today' => $sum($provider('gemini', $since(1)), 'images'),
            'gemini_month' => $sum($provider('gemini', $thisMonth), 'images'),
            'gemini_today_usd' => $usd($sum($provider('gemini', $since(1)))),
            'gemini_month_usd' => $usd($geminiMonth),
            'budget_usd' => $budget > 0 ? $budget : null,
            'over_budget' => $budget > 0 && $geminiMonth / 1_000_000 >= $budget * 0.8,
            'pollinations_today' => $sum($provider('pollinations', $since(1)), 'images'),
            'pollinations_month' => $sum($provider('pollinations', $thisMonth), 'images'),
            'billing_url' => 'https://aistudio.google.com/usage',
        ];

        // Everything else (free OpenRouter models, Amazon), this month.
        $others = $rows->filter($thisMonth)->whereNotIn('provider', ['deepseek', 'gemini', 'pollinations'])->groupBy('provider')
            ->map(fn ($group, $name) => ['provider' => $name, 'requests' => (int) $group->sum('requests'), 'usd' => $usd((int) $group->sum('cost_micros'))])
            ->values()->all();

        $daily = [];
        for ($i = 13; $i >= 0; $i--) {
            $day = $today->copy()->subDays($i)->toDateString();
            $on = fn (string $name) => fn ($row) => $row->day === $day && $row->provider === $name;
            $daily[] = ['day' => $day, 'deepseek_usd' => $usd($sum($on('deepseek'))), 'gemini_usd' => $usd($sum($on('gemini'))),
                'deepseek_requests' => $sum($on('deepseek'), 'requests'), 'images' => $sum($on('gemini'), 'images') + $sum($on('pollinations'), 'images')];
        }

        return response()->json(['data' => compact('deepseek', 'images', 'others', 'daily')]);
    }
}
