<?php

namespace App\Http\Controllers\Console;

use App\Http\Controllers\Controller;
use Illuminate\Database\Query\Builder;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;

/** Shared helpers for the owner console endpoints (session guard, audit trail, no-store JSON). */
abstract class ConsoleController extends Controller
{
    /** @param array<string, mixed> $details */
    protected function audit(string $event, array $details = []): void
    {
        DB::table('admin_audit_events')->insert([
            'user_id' => Auth::guard('web')->id(), 'event' => $event,
            'details' => $details ? json_encode($details, JSON_UNESCAPED_UNICODE) : null, 'created_at' => now(),
        ]);
    }

    /** @param array<string, mixed> $payload */
    protected function json(array $payload, int $status = 200): JsonResponse
    {
        return response()->json($payload, $status)->header('Cache-Control', 'no-store');
    }

    /**
     * Pages a query and maps each row.
     *
     * @return array{data: array<int, mixed>, meta: array<string, int>}
     */
    protected function paginate(Builder $query, Request $request, callable $map, int $perPage = 25): array
    {
        $page = max(1, (int) $request->query('page', 1));
        $perPage = min(100, max(5, (int) $request->query('per_page', $perPage)));
        $total = (clone $query)->count();
        $rows = $query->forPage($page, $perPage)->get();

        return [
            'data' => $rows->map($map)->values()->all(),
            'meta' => ['page' => $page, 'per_page' => $perPage, 'total' => $total, 'last_page' => max(1, (int) ceil($total / $perPage))],
        ];
    }

    protected function iso(mixed $value): ?string
    {
        return $value ? Carbon::parse($value)->toIso8601String() : null;
    }

    /** Escapes LIKE wildcards in a user search term. */
    protected function like(string $term): string
    {
        return '%'.addcslashes(trim($term), '%_\\').'%';
    }
}
