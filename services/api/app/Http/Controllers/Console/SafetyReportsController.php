<?php

namespace App\Http\Controllers\Console;

use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/**
 * «البلاغات» (App Store guideline 1.2): what customers reported and what the content filters refused.
 * The owner removes reported content, dismisses the report, or suspends the account responsible.
 */
class SafetyReportsController extends ConsoleController
{
    public const REMOVED_REPLY = '(هذا الرد تشال بعد مراجعة بلاغ.)';

    public function index(Request $request): JsonResponse
    {
        $data = $request->validate(['status' => ['sometimes', 'nullable', 'in:open,removed,dismissed,suspended']]);
        $query = DB::table('content_reports as r')->leftJoin('messages as m', 'm.id', '=', 'r.message_id')
            ->leftJoin('conversations as c', 'c.id', '=', 'm.conversation_id')
            ->where('r.status', $data['status'] ?? 'open')->orderBy('r.id')
            ->select(['r.*', 'm.conversation_id', 'c.user_id as conversation_user_id']);
        $page = $this->paginate($query, $request, fn ($row) => [
            'id' => (int) $row->id, 'kind' => $row->kind, 'reason' => $row->reason, 'note' => $row->note,
            'snapshot' => $row->snapshot, 'status' => $row->status, 'reporter_id' => (int) $row->reporter_id,
            'reported_user_id' => $row->reported_user_id === null ? null : (int) $row->reported_user_id,
            'message_id' => $row->message_id === null ? null : (int) $row->message_id,
            'conversation_id' => $row->conversation_id === null ? null : (int) $row->conversation_id,
            'created_at' => $this->iso($row->created_at), 'resolved_at' => $this->iso($row->resolved_at),
        ]);
        $page['summary'] = [
            'open' => DB::table('content_reports')->where('status', 'open')->count(),
            'oldest_open_at' => $this->iso(DB::table('content_reports')->where('status', 'open')->min('created_at')),
            'refused_today' => DB::table('safety_events')->where('created_at', '>=', now()->subDay())->where('category', '!=', 'suspended')->count(),
            'auto_suspended_week' => DB::table('safety_events')->where('category', 'suspended')->where('created_at', '>=', now()->subWeek())->count(),
        ];

        return $this->json($page);
    }

    /** What the filters refused, newest first (the excerpt is kept short). */
    public function events(Request $request): JsonResponse
    {
        $query = DB::table('safety_events')->orderByDesc('id');
        if ($request->filled('user_id')) {
            $query->where('user_id', (int) $request->query('user_id'));
        }

        return $this->json($this->paginate($query, $request, fn ($row) => [
            'id' => (int) $row->id, 'user_id' => $row->user_id === null ? null : (int) $row->user_id, 'where' => $row->where,
            'category' => $row->category, 'excerpt' => $row->excerpt, 'created_at' => $this->iso($row->created_at),
        ], 50));
    }

    /**
     * remove: the reply is replaced for good (or the nickname reset); dismiss: nothing was wrong;
     * suspend: the reported student's account is suspended and their nickname reset.
     */
    public function resolve(Request $request, int $id): JsonResponse
    {
        $data = $request->validate(['action' => ['required', 'in:remove,dismiss,suspend']]);
        $report = DB::table('content_reports')->where('id', $id)->first();
        abort_if($report === null, 404);
        DB::transaction(function () use ($report, $data): void {
            if ($data['action'] !== 'dismiss') {
                if ($report->kind === 'message' && $report->message_id !== null) {
                    DB::table('messages')->where('id', $report->message_id)->where('role', 'assistant')->update(['content' => self::REMOVED_REPLY, 'updated_at' => now()]);
                }
                if ($report->kind === 'player' && $report->reported_user_id !== null) {
                    DB::table('study_profiles')->where('user_id', $report->reported_user_id)->update(['nickname' => 'طالب', 'updated_at' => now()]);
                }
            }
            if ($data['action'] === 'suspend' && $report->reported_user_id !== null) {
                DB::table('users')->where('id', $report->reported_user_id)->whereNull('suspended_at')
                    ->update(['suspended_at' => now(), 'suspended_reason' => 'Reported content (report #'.$report->id.')', 'updated_at' => now()]);
            }
            $status = ['remove' => 'removed', 'dismiss' => 'dismissed', 'suspend' => 'suspended'][$data['action']];
            // The same content reported by others is settled with it.
            DB::table('content_reports')->where('status', 'open')->where('kind', $report->kind)
                ->where(fn ($q) => $report->kind === 'message' ? $q->where('message_id', $report->message_id) : $q->where('reported_user_id', $report->reported_user_id))
                ->orWhere('id', $report->id)->update(['status' => $status, 'resolved_at' => now(), 'updated_at' => now()]);
        });
        $this->audit('safety.report_'.$data['action'], ['report_id' => $id]);

        return $this->json(['data' => ['id' => $id, 'status' => ['remove' => 'removed', 'dismiss' => 'dismissed', 'suspend' => 'suspended'][$data['action']]]]);
    }
}
