<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Conversation;
use App\Models\Message;
use Illuminate\Contracts\Encryption\DecryptException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

/**
 * App Store guideline 1.2: a customer can report any reply or picture the assistant made, and report
 * or block another student whose nickname they see on the leaderboard or in a challenge.
 * Every report waits in the owner's console («البلاغات»), where the owner removes the content,
 * dismisses the report or suspends the account.
 */
class SafetyController extends Controller
{
    public const REASONS = ['sexual', 'violence', 'hate', 'harassment', 'self_harm', 'illegal', 'spam', 'other'];

    /** Left empty: the app then thanks the customer in the language it is set to (report_sheet.dart). */
    public const THANKS = '';

    /** Another student, as the app knows them: an opaque token, never their account number. */
    public static function playerToken(int $userId): string
    {
        return Crypt::encryptString('player:'.$userId);
    }

    public static function playerId(string $token): ?int
    {
        try {
            $plain = Crypt::decryptString($token);
        } catch (DecryptException) {
            return null;
        }

        return preg_match('/^player:(\d+)$/', $plain, $m) === 1 ? (int) $m[1] : null;
    }

    /** @return list<int> the accounts this customer blocked */
    public static function blockedBy(int $userId): array
    {
        return DB::table('user_blocks')->where('user_id', $userId)->pluck('blocked_user_id')->map(fn ($id) => (int) $id)->all();
    }

    /** «بلّغ» under a reply: the reply (and its pictures) as the customer saw it goes to the owner. */
    public function reportMessage(Request $request, int $conversation, int $message): JsonResponse
    {
        $data = $request->validate(['reason' => ['required', Rule::in(self::REASONS)], 'note' => ['sometimes', 'nullable', 'string', 'max:500']]);
        $owned = Conversation::where('user_id', $request->user()->id)->whereNull('hidden_at')->findOrFail($conversation);
        $reply = Message::where('conversation_id', $owned->id)->where('role', 'assistant')->findOrFail($message);
        $existing = DB::table('content_reports')->where('reporter_id', $request->user()->id)->where('kind', 'message')->where('message_id', $reply->id)->first();
        if ($existing !== null) {
            return response()->json(['data' => ['id' => (int) $existing->id, 'status' => $existing->status], 'message' => self::THANKS]);
        }
        $id = DB::table('content_reports')->insertGetId([
            'reporter_id' => $request->user()->id, 'kind' => 'message', 'message_id' => $reply->id,
            'reason' => $data['reason'], 'note' => trim((string) ($data['note'] ?? '')) ?: null,
            'snapshot' => mb_substr((string) $reply->content, 0, 20000), 'status' => 'open', 'created_at' => now(), 'updated_at' => now(),
        ]);

        return response()->json(['data' => ['id' => $id, 'status' => 'open'], 'message' => self::THANKS], 201);
    }

    /** «بلّغ» / «احظر» on another student's row: reported to the owner, and blocked at once if asked. */
    public function reportPlayer(Request $request): JsonResponse
    {
        $data = $request->validate(['player' => ['required', 'string', 'max:1000'], 'reason' => ['required', Rule::in(self::REASONS)],
            'note' => ['sometimes', 'nullable', 'string', 'max:500'], 'block' => ['sometimes', 'boolean']]);
        $other = $this->other($request, $data['player']);
        $nickname = DB::table('study_profiles')->where('user_id', $other)->value('nickname');
        $id = DB::table('content_reports')->insertGetId([
            'reporter_id' => $request->user()->id, 'kind' => 'player', 'reported_user_id' => $other,
            'reason' => $data['reason'], 'note' => trim((string) ($data['note'] ?? '')) ?: null,
            'snapshot' => $nickname === null ? null : 'Nickname: '.$nickname, 'status' => 'open', 'created_at' => now(), 'updated_at' => now(),
        ]);
        if ($data['block'] ?? false) {
            DB::table('user_blocks')->insertOrIgnore(['user_id' => $request->user()->id, 'blocked_user_id' => $other, 'created_at' => now()]);
        }

        return response()->json(['data' => ['id' => $id, 'status' => 'open', 'blocked' => (bool) ($data['block'] ?? false)], 'message' => self::THANKS], 201);
    }

    /** «احظر»: the other student disappears from this customer's leaderboard and challenges at once. */
    public function block(Request $request): JsonResponse
    {
        $data = $request->validate(['player' => ['required', 'string', 'max:1000']]);
        $other = $this->other($request, $data['player']);
        DB::table('user_blocks')->insertOrIgnore(['user_id' => $request->user()->id, 'blocked_user_id' => $other, 'created_at' => now()]);

        return response()->json(['data' => ['blocked' => true], 'message' => 'تم الحظر. ما عاد يظهرلك في لوحة الشرف ولا التحديات.'], 201);
    }

    /** «المحظورين» in the settings: who this customer blocked, to unblock again. */
    public function blocks(Request $request): JsonResponse
    {
        $rows = DB::table('user_blocks as b')->leftJoin('study_profiles as p', 'p.user_id', '=', 'b.blocked_user_id')
            ->where('b.user_id', $request->user()->id)->orderByDesc('b.id')->get(['b.id', 'b.created_at', 'p.nickname']);

        return response()->json(['data' => $rows->map(fn ($row) => ['id' => (int) $row->id, 'nickname' => $row->nickname ?: 'طالب', 'blocked_at' => $row->created_at])->values()]);
    }

    public function unblock(Request $request, int $id): JsonResponse
    {
        DB::table('user_blocks')->where('user_id', $request->user()->id)->where('id', $id)->delete();

        return response()->json(['data' => ['blocked' => false]]);
    }

    private function other(Request $request, string $token): int
    {
        $other = self::playerId($token);
        if ($other === null || $other === (int) $request->user()->id || ! DB::table('users')->where('id', $other)->exists()) {
            throw ValidationException::withMessages(['player' => 'This player is not available.']);
        }

        return $other;
    }
}
