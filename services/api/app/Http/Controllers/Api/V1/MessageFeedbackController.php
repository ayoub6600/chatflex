<?php

namespace App\Http\Controllers\Api\V1;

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
 */
class MessageFeedbackController extends Controller
{
    public const REASON = '👎 الزبون ما عجبهش الرد';

    public function store(Request $request, int $conversation, int $message): JsonResponse
    {
        $data = $request->validate(['rating' => ['required', 'string', 'in:up,down,none']]);
        $owned = Conversation::where('user_id', $request->user()->id)->whereNull('hidden_at')->findOrFail($conversation);
        $reply = Message::where('conversation_id', $owned->id)->where('role', 'assistant')->findOrFail($message);

        DB::transaction(function () use ($data, $owned, $reply, $request): void {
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
                    'reason' => self::REASON, 'status' => 'pending', 'created_at' => now(), 'updated_at' => now(),
                ]);
            }
            DB::table('message_feedback')->updateOrInsert(['message_id' => $reply->id], [
                'user_id' => $request->user()->id, 'rating' => $data['rating'] === 'up' ? 1 : -1,
                'escalation_id' => $escalation, 'created_at' => $existing?->created_at ?? now(), 'updated_at' => now(),
            ]);
        });

        return response()->json(['data' => ['message_id' => $reply->id, 'rating' => $data['rating']]]);
    }

    private function withdrawQuestion(?int $escalation): void
    {
        if ($escalation !== null) {
            DB::table('ai_escalations')->where('id', $escalation)->where('status', 'pending')->delete();
        }
    }
}
