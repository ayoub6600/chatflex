<?php

namespace App\Domains\Ai\Usage;

use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Throwable;

/** What is left in the DeepSeek wallet, from DeepSeek's own balance API (cached a few minutes). */
final class DeepSeekBalance
{
    /** @return array{available: bool, total: float, granted: float, topped_up: float, currency: string}|null */
    public static function fetch(bool $fresh = false): ?array
    {
        $key = trim((string) config('chatflex.deepseek.api_key', ''));
        if ($key === '') {
            return null;
        }
        if ($fresh) {
            Cache::forget('deepseek-balance');
        }

        return Cache::remember('deepseek-balance', 300, function () use ($key) {
            try {
                $response = Http::withToken($key)->acceptJson()->connectTimeout(5)->timeout(10)->get('https://api.deepseek.com/user/balance');
            } catch (Throwable) {
                return null;
            }
            $infos = collect((array) $response->json('balance_infos', []));
            $info = $infos->firstWhere('currency', 'USD') ?? $infos->first();
            if (! $response->successful() || ! is_array($info)) {
                return null;
            }

            return [
                'available' => (bool) $response->json('is_available'),
                'total' => (float) ($info['total_balance'] ?? 0),
                'granted' => (float) ($info['granted_balance'] ?? 0),
                'topped_up' => (float) ($info['topped_up_balance'] ?? 0),
                'currency' => (string) ($info['currency'] ?? 'USD'),
            ];
        });
    }
}
