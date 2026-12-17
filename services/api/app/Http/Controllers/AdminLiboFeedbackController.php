<?php

namespace App\Http\Controllers;

use App\Domains\Libo\FeedbackDataset;
use App\Domains\Libo\PiiScrubber;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;
use Symfony\Component\HttpFoundation\StreamedResponse;

/**
 * Owner review of customer 👍 / 👎 ratings («تقييمات الزباين»). The owner approves a reply as a
 * good example, writes the right reply for a bad one, or rejects it. Only approved rows become
 * Libo training data (FeedbackDataset), downloadable here as JSON Lines.
 */
class AdminLiboFeedbackController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $data = $request->validate([
            'status' => ['sometimes', 'in:pending,approved,rejected'],
            'rating' => ['sometimes', 'nullable', 'in:up,down'],
        ]);
        $status = $data['status'] ?? 'pending';
        $query = DB::table('message_feedback as f')->join('messages as a', 'a.id', '=', 'f.message_id')
            ->leftJoin('ai_escalations as e', 'e.id', '=', 'f.escalation_id')
            ->leftJoin('messages as fix', 'fix.id', '=', 'e.reply_message_id')
            ->where('f.review_status', $status)
            ->select(['f.id', 'f.rating', 'f.comment', 'f.ideal_reply', 'f.review_status', 'f.created_at', 'f.reviewed_at',
                'a.id as assistant_id', 'a.conversation_id', 'a.content as reply', 'fix.content as fixed'])
            ->orderBy('f.id', $status === 'pending' ? 'asc' : 'desc')->limit(100);
        if (! empty($data['rating'])) {
            $query->where('f.rating', $data['rating'] === 'up' ? 1 : -1);
        }
        $rows = $query->get()->map(fn ($row) => [
            'id' => (int) $row->id,
            'rating' => (int) $row->rating > 0 ? 'up' : 'down',
            'question' => FeedbackDataset::promptFor((int) $row->conversation_id, (int) $row->assistant_id),
            'reply' => $row->reply,
            'comment' => $row->comment,
            'ideal_reply' => $row->ideal_reply ?? $row->fixed,
            'status' => $row->review_status,
            'conversation_id' => (int) $row->conversation_id,
            'created_at' => $row->created_at,
        ]);
        $counts = DB::table('message_feedback')->selectRaw('review_status, count(*) as n')->groupBy('review_status')->pluck('n', 'review_status');

        return $this->noStore(['data' => $rows, 'meta' => [
            'pending' => (int) ($counts['pending'] ?? 0),
            'approved' => (int) ($counts['approved'] ?? 0),
            'rejected' => (int) ($counts['rejected'] ?? 0),
        ]]);
    }

    public function review(Request $request, int $id): JsonResponse
    {
        $data = $request->validate([
            'decision' => ['required', 'in:approve,reject,pending'],
            'ideal_reply' => ['sometimes', 'nullable', 'string', 'max:4000'],
        ]);
        $ideal = trim((string) ($data['ideal_reply'] ?? '')) ?: null;
        $row = DB::table('message_feedback as f')->leftJoin('ai_escalations as e', 'e.id', '=', 'f.escalation_id')
            ->where('f.id', $id)->first(['f.id', 'f.rating', 'e.reply_message_id']);
        abort_unless($row !== null, 404);
        if ($data['decision'] === 'approve' && (int) $row->rating < 0 && $ideal === null && $row->reply_message_id === null) {
            throw ValidationException::withMessages(['ideal_reply' => 'اكتب الرد الصح قبل ما تعتمد رد عليه 👎.']);
        }
        DB::transaction(function () use ($id, $data, $ideal): void {
            $reviewed = $data['decision'] !== 'pending';
            DB::table('message_feedback')->where('id', $id)->update([
                'review_status' => match ($data['decision']) {
                    'approve' => 'approved', 'reject' => 'rejected', default => 'pending'
                },
                'ideal_reply' => $ideal,
                'reviewed_by' => $reviewed ? Auth::guard('web')->id() : null,
                'reviewed_at' => $reviewed ? now() : null,
            ]);
            DB::table('admin_audit_events')->insert([
                'user_id' => Auth::guard('web')->id(), 'event' => 'libo.feedback.reviewed',
                'details' => json_encode(['feedback_id' => $id, 'decision' => $data['decision'], 'edited' => $ideal !== null]), 'created_at' => now(),
            ]);
        });

        return $this->noStore(['data' => ['id' => $id, 'status' => $data['decision'] === 'approve' ? 'approved' : ($data['decision'] === 'reject' ? 'rejected' : 'pending')]]);
    }

    /** Approved examples as JSON Lines (sft or preference), scrubbed, ready for LoRA fine-tuning. */
    public function export(Request $request): StreamedResponse
    {
        $kind = $request->validate(['kind' => ['sometimes', 'in:sft,preference']])['kind'] ?? 'sft';
        DB::table('admin_audit_events')->insert([
            'user_id' => Auth::guard('web')->id(), 'event' => 'libo.feedback.exported',
            'details' => json_encode(['kind' => $kind]), 'created_at' => now(),
        ]);
        $scrubber = new PiiScrubber(DB::table('users')->select('name')->cursor()->map(fn ($u) => (string) $u->name));

        return response()->streamDownload(function () use ($scrubber, $kind): void {
            foreach (FeedbackDataset::rows($scrubber) as [$file, $row]) {
                if ($file === $kind) {
                    echo json_encode($row, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES)."\n";
                }
            }
        }, 'libo-'.$kind.'-'.now()->format('Y-m-d').'.jsonl', [
            'Content-Type' => 'application/x-ndjson; charset=utf-8', 'Cache-Control' => 'no-store',
        ]);
    }

    /** @param array<string, mixed> $payload */
    private function noStore(array $payload, int $status = 200): JsonResponse
    {
        return response()->json($payload, $status)->header('Cache-Control', 'no-store');
    }
}
