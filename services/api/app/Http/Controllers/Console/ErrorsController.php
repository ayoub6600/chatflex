<?php

namespace App\Http\Controllers\Console;

use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** «الأخطاء»: what went wrong for customers, grouped, with the owner's note on cause and fix. */
class ErrorsController extends ConsoleController
{
    public function index(Request $request): JsonResponse
    {
        $data = $request->validate(['status' => ['sometimes', 'nullable', 'in:all,open,resolved,ignored'], 'source' => ['sometimes', 'nullable', 'in:all,app,server']]);
        $status = $data['status'] ?? 'open';
        $query = DB::table('app_errors')->orderByDesc('last_seen_at');
        if ($status !== 'all') {
            $query->where('status', $status);
        }
        if (filled($data['source'] ?? null) && $data['source'] !== 'all') {
            $query->where('source', $data['source']);
        }
        $page = $this->paginate($query, $request, fn ($row) => [
            'id' => (int) $row->id, 'source' => $row->source, 'kind' => $row->kind, 'code' => $row->code,
            'message' => $row->message, 'count' => (int) $row->count, 'status' => $row->status, 'note' => $row->note,
            'platform' => $row->platform, 'app_version' => $row->app_version, 'user_id' => $row->user_id === null ? null : (int) $row->user_id,
            'context' => $row->context === null ? null : json_decode($row->context, true),
            'first_seen_at' => $this->iso($row->first_seen_at), 'last_seen_at' => $this->iso($row->last_seen_at),
        ]);
        $page['summary'] = [
            'open' => DB::table('app_errors')->where('status', 'open')->count(),
            'today' => (int) DB::table('app_errors')->where('last_seen_at', '>=', now()->subDay())->sum('count'),
        ];

        return $this->json($page);
    }

    public function update(Request $request, int $id): JsonResponse
    {
        $data = $request->validate(['status' => ['required', 'in:open,resolved,ignored'], 'note' => ['nullable', 'string', 'max:2000']]);
        $updated = DB::table('app_errors')->where('id', $id)->update(['status' => $data['status'], 'note' => $data['note'] ?? null, 'updated_at' => now()]);
        abort_if($updated === 0, 404);
        $this->audit('error.'.$data['status'], ['id' => $id]);

        return $this->json(['ok' => true]);
    }
}
