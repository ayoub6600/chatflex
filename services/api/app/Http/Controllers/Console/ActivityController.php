<?php

namespace App\Http\Controllers\Console;

use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** Operations log: every assistant request with its provider and tokens, and the owner audit trail. */
class ActivityController extends ConsoleController
{
    public function requests(Request $request): JsonResponse
    {
        $data = $request->validate(['status' => ['sometimes', 'nullable', 'in:all,completed,failed,pending'], 'provider' => ['sometimes', 'nullable', 'string', 'max:32']]);
        $query = DB::table('conversation_requests as r')->join('conversations as c', 'c.id', '=', 'r.conversation_id')
            ->join('users as u', 'u.id', '=', 'c.user_id')->orderByDesc('r.id')
            ->select(['r.id', 'r.status', 'r.provider', 'r.model_id', 'r.input_tokens', 'r.output_tokens', 'r.created_at', 'r.conversation_id', 'u.id as user_id', 'u.email as user_email']);
        if (filled($data['status'] ?? null) && $data['status'] !== 'all') {
            $query->where('r.status', $data['status']);
        }
        if (filled($data['provider'] ?? null)) {
            $query->where('r.provider', $data['provider']);
        }
        $page = $this->paginate($query, $request, fn ($row) => [
            'id' => (int) $row->id, 'status' => $row->status, 'provider' => $row->provider, 'model' => $row->model_id,
            'input_tokens' => $row->input_tokens === null ? null : (int) $row->input_tokens,
            'output_tokens' => $row->output_tokens === null ? null : (int) $row->output_tokens,
            'created_at' => $this->iso($row->created_at), 'conversation_id' => (int) $row->conversation_id,
            'user' => ['id' => (int) $row->user_id, 'email' => $row->user_email],
        ]);
        $page['summary'] = DB::table('conversation_requests')->where('created_at', '>=', now()->subDays(30))->whereNotNull('provider')
            ->selectRaw('provider, COUNT(*) AS requests, COALESCE(SUM(input_tokens), 0) AS input_tokens, COALESCE(SUM(output_tokens), 0) AS output_tokens')
            ->groupBy('provider')->orderByDesc('requests')->get()
            ->map(fn ($row) => ['provider' => $row->provider, 'requests' => (int) $row->requests, 'input_tokens' => (int) $row->input_tokens, 'output_tokens' => (int) $row->output_tokens])->all();

        return $this->json($page);
    }

    public function auditLog(Request $request): JsonResponse
    {
        $data = $request->validate(['event' => ['sometimes', 'nullable', 'string', 'max:60']]);
        $query = DB::table('admin_audit_events as a')->leftJoin('users as u', 'u.id', '=', 'a.user_id')->orderByDesc('a.id')
            ->select(['a.id', 'a.event', 'a.details', 'a.created_at', 'u.name as actor_name', 'u.email as actor_email']);
        if (filled($data['event'] ?? null)) {
            $query->where('a.event', 'like', addcslashes($data['event'], '%_\\').'%');
        }

        return $this->json($this->paginate($query, $request, fn ($row) => [
            'id' => (int) $row->id, 'event' => $row->event, 'details' => $row->details ? json_decode($row->details, true) : null,
            'created_at' => $this->iso($row->created_at), 'actor' => $row->actor_name ? ['name' => $row->actor_name, 'email' => $row->actor_email] : null,
        ], 30));
    }
}
