<?php

namespace App\Http\Controllers\Console;

use App\Domains\Ai\AiRuntime;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/** Live numbers for the console home page. */
class OverviewController extends ConsoleController
{
    public function __invoke(AiRuntime $runtime): JsonResponse
    {
        $today = now()->startOfDay();
        $since = now()->subDays(13)->startOfDay();
        $runtimeSnapshot = $runtime->snapshot();

        $daily = fn (string $table, ?callable $scope = null) => (function () use ($table, $scope, $since) {
            $query = DB::table($table)->where('created_at', '>=', $since);
            if ($scope) {
                $scope($query);
            }

            return $query->selectRaw('DATE(created_at) AS day, COUNT(*) AS total')->groupBy('day')->pluck('total', 'day');
        })();
        $messages = $daily('messages', fn ($q) => $q->where('role', 'user'));
        $signups = $daily('users');
        $series = [];
        for ($day = $since->copy(); $day->lte($today); $day->addDay()) {
            $key = $day->toDateString();
            $series[] = ['day' => $key, 'messages' => (int) ($messages[$key] ?? 0), 'signups' => (int) ($signups[$key] ?? 0)];
        }

        $cards = DB::table('recharge_cards')->selectRaw('status, COUNT(*) AS total')->groupBy('status')->pluck('total', 'status');
        $requestsToday = DB::table('conversation_requests')->where('created_at', '>=', $today)
            ->selectRaw('status, COUNT(*) AS total')->groupBy('status')->pluck('total', 'status');

        return $this->json(['data' => [
            'users' => [
                'total' => DB::table('users')->count(),
                'new_7d' => DB::table('users')->where('created_at', '>=', now()->subDays(7))->count(),
                'verified' => DB::table('users')->whereNotNull('email_verified_at')->count(),
                'suspended' => DB::table('users')->whereNotNull('suspended_at')->count(),
                'admins' => DB::table('users')->where('is_admin', true)->count(),
            ],
            'conversations' => [
                'total' => DB::table('conversations')->count(),
                'messages_today' => DB::table('messages')->where('role', 'user')->where('created_at', '>=', $today)->count(),
                'requests_today' => (int) $requestsToday->sum(),
                'failed_today' => (int) ($requestsToday['failed'] ?? 0),
            ],
            'billing' => [
                'active_subscriptions' => DB::table('subscriptions')->where('ends_at', '>', now())->count(),
                'revenue_30d_minor' => (int) DB::table('subscriptions')->where('created_at', '>=', now()->subDays(30))->sum('price_minor'),
                'revenue_total_minor' => (int) DB::table('subscriptions')->sum('price_minor'),
                'cards_unused' => (int) ($cards['unused'] ?? 0),
                'cards_redeemed' => (int) ($cards['redeemed'] ?? 0),
                'plans_enforced' => (bool) config('chatflex.plans_enforced', false),
            ],
            'teaching' => [
                'pending_escalations' => DB::table('ai_escalations')->where('status', 'pending')->count(),
                'active_lessons' => DB::table('dialect_lessons')->where('active', true)->count(),
                'unmet_open' => DB::table('unmet_requests')->where('status', 'open')->count(),
            ],
            'ai' => [
                'provider' => $runtimeSnapshot['provider'],
                'platform_daily_limit' => $runtimeSnapshot['platform_daily_limit'],
                'platform_attempts_today' => $runtimeSnapshot['storage_ready'] ? $runtime->attempts('platform', 0) : 0,
            ],
            'daily' => $series,
            'recent_users' => DB::table('users')->orderByDesc('id')->limit(5)->get(['id', 'name', 'email', 'created_at'])
                ->map(fn ($user) => ['id' => (int) $user->id, 'name' => $user->name, 'email' => $user->email,
                    'created_at' => $this->iso($user->created_at)])->all(),
            'recent_activity' => DB::table('admin_audit_events as a')->leftJoin('users as u', 'u.id', '=', 'a.user_id')
                ->orderByDesc('a.id')->limit(8)->get(['a.id', 'a.event', 'a.created_at', 'u.name'])
                ->map(fn ($row) => ['id' => (int) $row->id, 'event' => $row->event, 'actor' => $row->name,
                    'created_at' => Carbon::parse($row->created_at)->toIso8601String()])->all(),
        ]]);
    }
}
