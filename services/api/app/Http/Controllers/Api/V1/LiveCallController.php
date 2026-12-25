<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Ai\Live\LiveCalls;
use App\Domains\Ai\Live\LiveTools;
use App\Domains\Ai\Speech\VoiceAllowance;
use App\Domains\Safety\ContentSafety;
use App\Domains\Teaching\DialectTeacher;
use App\Domains\Teaching\OwnerLearning;
use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

/** Gemini Live voice calls: the app asks here for a locked single-use token, then talks to Google directly. */
class LiveCallController extends Controller
{
    /** Whether this account gets the live call (otherwise the app keeps the classic voice mode). */
    public function configuration(Request $request, LiveCalls $live, VoiceAllowance $allowance): JsonResponse
    {
        $user = $request->user();

        return response()->json(['data' => [
            'available' => $live->allowed($user) && ! $allowance->blocked($user),
            'max_seconds' => $this->maxSeconds($user, $allowance),
        ]])->header('Cache-Control', 'no-store');
    }

    public function start(Request $request, LiveCalls $live, VoiceAllowance $allowance): JsonResponse
    {
        $user = $request->user();
        if (! $live->configured()) {
            return $this->error('live_unavailable', 503);
        }
        if (! $live->allowed($user)) {
            return $this->error('live_not_allowed', 403);
        }
        if ($allowance->blocked($user)) {
            return $this->error('voice_limit', 402);
        }
        $today = now('UTC')->startOfDay();
        $mine = DB::table('live_sessions')->where('user_id', $user->id)->where('created_at', '>=', $today)->count();
        $everyone = DB::table('live_sessions')->where('created_at', '>=', $today)->count();
        if ((! $user->is_admin && $mine >= (int) config('chatflex.live.user_daily_sessions'))
            || $everyone >= (int) config('chatflex.live.global_daily_sessions')) {
            return $this->error('live_daily_limit', 429);
        }
        $data = $request->validate([
            'voice' => ['nullable', 'string', Rule::in(array_keys(LiveCalls::VOICES))],
            // Interpreter mode: the other person's language.
            'translate' => ['nullable', 'string', Rule::in(array_keys(LiveCalls::LANGUAGES))],
            // «في السيارة»: hands-free while driving (short answers, nothing to look at).
            'mode' => ['nullable', 'string', Rule::in(LiveCalls::MODES)],
        ]);
        $voice = $data['voice'] ?? null;
        $translate = $data['translate'] ?? null;
        $mode = $data['mode'] ?? 'chat';
        $seconds = $this->maxSeconds($user, $allowance);
        $minted = $live->token($user, $seconds, $voice, $translate, $mode);
        if ($minted['token'] === null) {
            return $this->error('live_token_failed', 502);
        }
        $id = DB::table('live_sessions')->insertGetId([
            'user_id' => $user->id, 'model' => (string) config('chatflex.live.model'), 'voice' => $live->voice($voice),
            'mode' => $mode, 'translate' => $translate, 'status' => 'started', 'max_seconds' => $seconds, 'created_at' => now(), 'updated_at' => now(),
        ]);

        return response()->json(['data' => [
            'session_id' => $id, 'token' => $minted['token'], 'ws_url' => config('chatflex.live.ws_url'),
            'setup' => $minted['setup'], 'max_seconds' => $seconds,
        ]], 201)->header('Cache-Control', 'no-store');
    }

    /** The call ended: talk time (never more than the server measured) and what both sides said. */
    public function end(Request $request, int $session, VoiceAllowance $allowance): JsonResponse
    {
        $data = $request->validate([
            'seconds' => ['required', 'integer', 'min:0', 'max:86400'],
            'transcript' => ['sometimes', 'array', 'max:400'],
            'transcript.*.role' => ['required_with:transcript', 'in:user,model'],
            'transcript.*.text' => ['required_with:transcript', 'string', 'max:2000'],
            'usage' => ['sometimes', 'array', 'max:20'],
        ]);
        $user = $request->user();
        $seconds = DB::transaction(function () use ($user, $session, $data, $allowance) {
            $row = DB::table('live_sessions')->where('id', $session)->where('user_id', $user->id)->lockForUpdate()->first();
            abort_if($row === null, 404);
            if ($row->status !== 'started') {
                return (int) $row->seconds;
            }
            $elapsed = max(0, now()->getTimestamp() - Carbon::parse($row->created_at)->getTimestamp());
            $seconds = min((int) $data['seconds'], $elapsed, (int) $row->max_seconds);
            DB::table('live_sessions')->where('id', $row->id)->update([
                'status' => 'ended', 'seconds' => $seconds, 'ended_at' => now(), 'updated_at' => now(),
                'transcript' => isset($data['transcript']) ? json_encode(array_map(
                    fn ($line) => ['role' => $line['role'], 'text' => trim($line['text'])], $data['transcript']), JSON_UNESCAPED_UNICODE) : null,
                'usage' => isset($data['usage']) ? json_encode($data['usage']) : null,
            ]);
            $allowance->recordSeconds($user, $seconds);
            if ($row->translate === null) {
                $this->checkTranscript((int) $user->id, $data['transcript'] ?? []);
            }

            return $seconds;
        });

        return response()->json(['data' => ['seconds' => $seconds]]);
    }

    /**
     * The voice goes straight between the phone and Google, so what was said is checked when the call ends.
     * One entry a call at most: speech is sometimes misheard, and one call must not suspend an account.
     * An interpreter call is not checked: the words are someone else's (a patient, a witness).
     *
     * @param  array<int, array{role: string, text: string}>  $transcript
     */
    private function checkTranscript(int $userId, array $transcript): void
    {
        foreach ($transcript as $line) {
            if (($blocked = ContentSafety::local($line['text'])) !== null) {
                app(ContentSafety::class)->record($userId, $line['role'] === 'user' ? 'voice' : 'voice_reply', $blocked, $line['text']);

                return;
            }
        }
    }

    /**
     * Google's connection ended (about every 10 minutes) but the call hasn't: a new single-use token
     * with the same octopus and the resumption handle, for the time the call has left.
     */
    public function resume(Request $request, int $session, LiveCalls $live): JsonResponse
    {
        $user = $request->user();
        $data = $request->validate(['handle' => ['required', 'string', 'max:512']]);
        $row = DB::table('live_sessions')->where('id', $session)->where('user_id', $user->id)->where('status', 'started')->first();
        abort_if($row === null, 404);
        $left = (int) $row->max_seconds - max(0, now()->getTimestamp() - Carbon::parse($row->created_at)->getTimestamp());
        if ($left < 15 || (int) $row->resumes >= (int) config('chatflex.live.max_resumes', 5) || ! $live->allowed($user)) {
            return $this->error('live_resume_refused', 409);
        }
        $minted = $live->token($user, $left, (string) $row->voice, $row->translate, (string) $row->mode, $data['handle']);
        if ($minted['token'] === null) {
            return $this->error('live_token_failed', 502);
        }
        DB::table('live_sessions')->where('id', $row->id)->increment('resumes', 1, ['updated_at' => now()]);

        return response()->json(['data' => [
            'token' => $minted['token'], 'ws_url' => config('chatflex.live.ws_url'), 'setup' => $minted['setup'], 'seconds_left' => $left,
        ]])->header('Cache-Control', 'no-store');
    }

    /**
     * The octopus wants to do something during the call (save a memory, write to the chat, order…):
     * the phone relays Gemini's function call here, with the customer's last words for the yes-check.
     */
    public function tool(Request $request, int $session, LiveTools $tools): JsonResponse
    {
        $user = $request->user();
        $data = $request->validate([
            'name' => ['required', 'string', Rule::in(LiveTools::SERVER_TOOLS)],
            'args' => ['sometimes', 'array', 'max:10'],
            'heard' => ['sometimes', 'nullable', 'string', 'max:2000'],
            // This app version can share the phone's location for an order.
            'can_locate' => ['sometimes', 'boolean'],
        ]);
        $row = DB::table('live_sessions')->where('id', $session)->where('user_id', $user->id)->where('status', 'started')->first(['id', 'mode']);
        abort_if($row === null, 404);
        // The interpreter only translates: it never acts for anyone.
        abort_if($row->mode === 'translate' || DB::table('live_sessions')->where('id', $row->id)->whereNotNull('translate')->exists(), 403);

        return response()->json(['data' => $tools->run($user, $data['name'], $data['args'] ?? [], (string) ($data['heard'] ?? ''), (bool) ($data['can_locate'] ?? false))]);
    }

    /** The owner said «remember this» during a live call (the phone relays Gemini's tool call). */
    public function remember(Request $request, int $session, OwnerLearning $learning): JsonResponse
    {
        $user = $request->user();
        abort_unless((bool) $user->is_admin, 403);
        $data = $request->validate(['text' => ['required', 'string', 'min:3', 'max:2000']]);
        $owned = DB::table('live_sessions')->where('id', $session)->where('user_id', $user->id)->where('status', 'started')->exists();
        abort_unless($owned, 404);
        $learning->teach((int) $user->id, ['phrase' => DialectTeacher::KNOWLEDGE_PHRASE, 'guidance' => trim($data['text']), 'source' => DialectTeacher::KNOWLEDGE]);

        return response()->json(['data' => ['saved' => true]]);
    }

    private function maxSeconds(User $user, VoiceAllowance $allowance): int
    {
        $max = (int) config('chatflex.live.max_seconds', 600);
        $left = $allowance->secondsLeft($user);

        return $left === null ? $max : max(0, min($max, $left));
    }

    private function error(string $code, int $status): JsonResponse
    {
        return response()->json(['code' => $code, 'message' => match ($code) {
            'live_unavailable' => 'Live calls are not available yet.',
            'live_not_allowed' => 'Live calls are in testing.',
            'voice_limit' => 'Your voice minutes are used up.',
            'live_daily_limit' => 'Too many calls today.',
            'live_resume_refused' => 'The call has no time left.',
            default => 'The call could not start. Try again.',
        }], $status);
    }
}
