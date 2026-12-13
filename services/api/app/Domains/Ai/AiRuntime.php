<?php

namespace App\Domains\Ai;

use App\Domains\Ai\Data\AiAdmissionDenied;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

final class AiRuntime
{
    /** @return array<string, mixed> */
    public function snapshot(): array
    {
        $row = Schema::hasTable('ai_runtime_settings') ? DB::table('ai_runtime_settings')->find(1) : null;

        return $this->profile($row);
    }

    /** @return array<string, mixed> */
    public function profile(?object $row): array
    {
        return [
            'provider' => $row?->provider_override ?? config('chatflex.ai_provider', 'mock'),
            'free_model' => $row?->free_model ?? config('chatflex.openrouter_free.model', 'openrouter/free'),
            'max_output_tokens' => (int) ($row?->max_output_tokens ?? config('chatflex.openrouter_free.max_output_tokens', 512)),
            'platform_daily_limit' => (int) ($row?->platform_daily_limit ?? 40),
            'account_daily_limit' => (int) ($row?->account_daily_limit ?? 10),
            'revision' => (int) ($row?->revision ?? 0),
            'storage_ready' => $row !== null,
        ];
    }

    /**
     * Must be called inside the same transaction that creates the unique conversation request.
     * The owner's account skips the per-account trial cap, but still counts toward the platform cap.
     * A message paid from a subscription skips both free caps.
     */
    public function admit(int $userId, string $provider, bool $skipAccountLimit = false, bool $skipPlatformLimit = false): void
    {
        if (! Schema::hasTable('ai_runtime_settings')) {
            throw new AiAdmissionDenied('ai_configuration_unavailable', 503);
        }
        $row = DB::table('ai_runtime_settings')->where('id', 1)->lockForUpdate()->first();
        if (! $row) {
            throw new AiAdmissionDenied('ai_configuration_unavailable', 503);
        }
        $profile = $this->profile($row);
        if ($profile['provider'] !== $provider) {
            throw new AiAdmissionDenied('ai_settings_changed', 409);
        }
        if ($provider === 'mock') {
            return;
        }
        $day = now('UTC')->toDateString();
        $scopes = $skipPlatformLimit ? [] : [['platform', 0, $profile['platform_daily_limit']]];
        if (! $skipAccountLimit) {
            $scopes[] = ['account', $userId, $profile['account_daily_limit']];
        }
        foreach ($scopes as [$scope, $id, $limit]) {
            DB::table('ai_daily_attempts')->insertOrIgnore(['day' => $day, 'scope' => $scope, 'scope_id' => $id, 'attempts' => 0]);
            $updated = DB::table('ai_daily_attempts')->where('day', $day)->where('scope', $scope)->where('scope_id', $id)
                ->where('attempts', '<', $limit)->increment('attempts');
            // Past the free daily quota, a free extra message earned by inviting friends is spent instead.
            if ($updated !== 1 && $scope === 'account' && DB::table('users')->where('id', $id)->where('bonus_messages', '>', 0)->decrement('bonus_messages') === 1) {
                continue;
            }
            if ($updated !== 1) {
                throw new AiAdmissionDenied($scope === 'platform' ? 'platform_daily_limit' : 'account_daily_limit', 429);
            }
        }
    }

    public function attempts(string $scope, int $id): int
    {
        return (int) DB::table('ai_daily_attempts')->where('day', now('UTC')->toDateString())
            ->where('scope', $scope)->where('scope_id', $id)->value('attempts');
    }

    /** @return array<string, mixed> */
    public function accountUsage(int $userId): array
    {
        $profile = $this->snapshot();
        if (! $profile['storage_ready']) {
            return ['available' => false, 'applies' => false, 'used' => null, 'limit' => null, 'bonus' => 0, 'resets_at' => null, 'timezone' => 'UTC'];
        }

        return [
            'available' => true,
            'applies' => $profile['provider'] !== 'mock',
            'used' => $this->attempts('account', $userId),
            'limit' => $profile['account_daily_limit'],
            // Extra messages from invites, spent after the daily quota.
            'bonus' => (int) DB::table('users')->where('id', $userId)->value('bonus_messages'),
            'resets_at' => now('UTC')->startOfDay()->addDay()->toIso8601String(),
            'timezone' => 'UTC',
        ];
    }
}
