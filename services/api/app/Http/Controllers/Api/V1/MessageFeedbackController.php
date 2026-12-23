<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\NanoLibo\Samples;
use App\Http\Controllers\Controller;
use App\Models\Conversation;
use App\Models\Message;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/**
 * A customer's 👍 / 👎 on one assistant reply. A 👎 puts the exchange in the owner's
 * "teach the dialect" queue so the owner can correct it; taking the 👎 back removes
 * that question again while the owner has not answered it yet.
 *
 * The customer may add a short note (what was wrong, or the reply they expected). Every rating
 * waits in the owner's «تقييمات الزباين» review before it can become Libo training data.
 */
class MessageFeedbackController extends Controller
{
    public const REASON = '👎 الزبون ما عجبهش الرد';

    public function store(Request $request, int $conversation, int $message): JsonResponse
    {
        $data = $request->validate([
            'rating' => ['required', 'string', 'in:up,down,none'],
            'comment' => ['sometimes', 'nullable', 'string', 'max:1000'],
        ]);
        $comment = trim((string) ($data['comment'] ?? '')) ?: null;
        $owned = Conversation::where('user_id', $request->user()->id)->whereNull('hidden_at')->findOrFail($conversation);
        $reply = Message::where('conversation_id', $owned->id)->where('role', 'assistant')->findOrFail($message);

        DB::transaction(function () use ($data, $comment, $owned, $reply, $request): void {
            $existing = DB::table('message_feedback')->where('message_id', $reply->id)->lockForUpdate()->first();
            $this->withdrawQuestion($existing?->escalation_id);
            if ($data['rating'] === 'none') {
                DB::table('message_feedback')->where('message_id', $reply->id)->delete();

                return;
            }
            $escalation = null;
            if ($data['rating'] === 'down') {
                $question = Message::where('conversation_id', $owned->id)->where('role', 'user')
                    ->where('id', '<', $reply->id)->orderByDesc('id')->first();
                $escalation = DB::table('ai_escalations')->insertGetId([
                    'conversation_id' => $owned->id, 'user_message_id' => $question?->id,
                    'assistant_message_id' => $reply->id, 'question' => $question?->content ?? $reply->content,
                    'reason' => $comment === null ? self::REASON : mb_substr(self::REASON.' — «'.$comment.'»', 0, 300), 'status' => 'pending', 'created_at' => now(), 'updated_at' => now(),
                ]);
            }
            $rating = $data['rating'] === 'up' ? 1 : -1;
            $row = ['user_id' => $request->user()->id, 'rating' => $rating, 'comment' => $comment,
                'escalation_id' => $escalation, 'created_at' => $existing?->created_at ?? now(), 'updated_at' => now()];
            // A changed rating or note goes back to the owner for review.
            if ($existing === null || (int) $existing->rating !== $rating || $existing->comment !== $comment) {
                $row += ['review_status' => 'pending', 'ideal_reply' => null, 'reviewed_by' => null, 'reviewed_at' => null];
            }
            DB::table('message_feedback')->updateOrInsert(['message_id' => $reply->id], $row);
        });
        // A picture the customer did not like never trains «نانو ليبو».
        app(Samples::class)->rated($reply->id, ['up' => 1, 'down' => -1, 'none' => 0][$data['rating']]);

        return response()->json(['data' => ['message_id' => $reply->id, 'rating' => $data['rating']]]);
    }

    private function withdrawQuestion(?int $escalation): void
    {
        if ($escalation !== null) {
            DB::table('ai_escalations')->where('id', $escalation)->where('status', 'pending')->delete();
        }
    }
}
