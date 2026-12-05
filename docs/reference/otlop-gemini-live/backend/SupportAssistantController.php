<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\AssistantSession;
use App\Models\OtlopUser;
use App\Services\SupportAssistant\AssistantConversation;
use App\Services\SupportAssistant\AssistantSettings;
use App\Services\SupportAssistant\AssistantTools;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Validator;

/**
 * «فريق دعم أطلب» for the customer app (auth:sanctum). OFF unless Admin switched it on AND the customer is on the allowlist
 * AND the server has the Gemini key. The agent only builds a cart; the app hands it to the normal checkout.
 */
class SupportAssistantController extends Controller
{
    private const AUDIO_MIMES = ['audio/aac', 'audio/mp4', 'audio/m4a', 'audio/x-m4a', 'audio/mpeg', 'audio/mp3', 'audio/wav', 'audio/x-wav',
        'audio/ogg', 'audio/webm', 'audio/flac', 'audio/aiff'];

    public function __construct(
        private readonly AssistantSettings $settings,
        private readonly AssistantConversation $conversation,
        private readonly AssistantTools $tools,
    ) {
    }

    public function config(Request $request): JsonResponse
    {
        $user = $this->customer($request);
        $s = $this->settings->get();
        $on = $user !== null && $this->settings->enabledFor((int) $user->id);

        return response()->json(['success' => true, 'enabled' => $on,
            'team' => $on ? array_values(array_map([AssistantConversation::class, 'publicAgent'], array_filter($s['team'], fn ($a) => ! empty($a['on'])))) : [],
            'call_max_seconds' => (int) $s['call_max_seconds']]);
    }

    public function start(Request $request): JsonResponse
    {
        $user = $this->customer($request);
        if (! $user) {
            return $this->fail(403, 'customers_only', 'Customers only.');
        }
        $v = Validator::make($request->all(), [
            'agent_id' => 'required|string|max:8', 'mode' => 'required|in:call,text',
            'latitude' => 'nullable|numeric|between:-90,90', 'longitude' => 'nullable|numeric|between:-180,180', 'zone_id' => 'nullable|integer',
            'resume' => 'nullable|boolean', 'platform' => 'nullable|in:ios,android',
            // «نبي نكلم ريم»: the session whose transfer_to handed the customer to this agent
            'transfer_from' => 'nullable|string|size:36',
        ]);
        if ($v->fails()) {
            return $this->invalid($v);
        }
        $d = $v->validated();
        $hasLoc = isset($d['latitude'], $d['longitude']);
        $zone = $d['zone_id'] ?? $request->header('X-Zone-Id');
        [$status, $body] = $this->conversation->start($user, (string) $d['agent_id'], (string) $d['mode'],
            $hasLoc ? (float) $d['latitude'] : null, $hasLoc ? (float) $d['longitude'] : null, is_numeric($zone) ? (int) $zone : null,
            (bool) ($d['resume'] ?? false), $d['platform'] ?? null, $d['transfer_from'] ?? null);

        return response()->json($body, $status);
    }

    /** The earlier conversations with this agent, for the chat screen (GET /assistant/history?agent_id=a1). */
    public function history(Request $request): JsonResponse
    {
        $user = $this->customer($request);
        if (! $user || ! $this->settings->enabledFor((int) $user->id)) {
            return response()->json(['success' => true, 'sessions' => []]);
        }
        $agent = preg_match('/^a\d{1,2}$/', (string) $request->query('agent_id', '')) ? (string) $request->query('agent_id') : null;

        return response()->json(['success' => true, 'sessions' => $this->conversation->history($user, $agent, min(200, max(10, (int) $request->query('limit', 80))))]);
    }

    /** One server tool for the live call; the body is what the app forwards unchanged as functionResponse.response. */
    public function tool(Request $request, string $id): JsonResponse
    {
        $session = $this->session($request, $id);
        if ($session instanceof JsonResponse) {
            return $session;
        }
        $name = (string) $request->input('name', '');
        $args = $request->input('args', []);
        if (! in_array($name, AssistantTools::NAMES, true)) {
            return response()->json(['ok' => false, 'error' => 'unknown_tool']);
        }

        return response()->json($this->tools->run($session, $name, is_array($args) ? $args : []));
    }

    public function message(Request $request, string $id): JsonResponse
    {
        $session = $this->session($request, $id);
        if ($session instanceof JsonResponse) {
            return $session;
        }
        if ($session->mode !== 'text') {
            return $this->fail(409, 'not_text_session', 'This session is a call.');
        }
        $v = Validator::make($request->all(), [
            'text' => 'nullable|string|max:1000',
            // about two minutes of compressed audio
            'audio_base64' => 'nullable|string|max:3000000',
            'audio_mime' => 'nullable|required_with:audio_base64|string|in:' . implode(',', self::AUDIO_MIMES),
        ]);
        if ($v->fails()) {
            return $this->invalid($v);
        }
        $text = trim((string) $request->input('text', ''));
        $audio = $request->filled('audio_base64') ? preg_replace('/\s+/', '', (string) $request->input('audio_base64')) : null;
        if ($audio !== null && (base64_decode($audio, true) === false || strlen($audio) < 100)) {
            return $this->fail(422, 'invalid_audio', 'The voice note could not be read.');
        }
        if ($text === '' && $audio === null) {
            return $this->fail(422, 'empty_message', 'Write a message or record a voice note.');
        }
        $mime = $audio !== null ? strtolower((string) $request->input('audio_mime')) : null;
        $mime = in_array($mime, ['audio/m4a', 'audio/x-m4a'], true) ? 'audio/mp4' : ($mime === 'audio/x-wav' ? 'audio/wav' : $mime);

        [$status, $body] = $this->conversation->message($session, $session->user, $text !== '' ? $text : null, $audio, $mime);

        return response()->json($body, $status);
    }

    public function end(Request $request, string $id): JsonResponse
    {
        $session = $this->session($request, $id, false);
        if ($session instanceof JsonResponse) {
            return $session;
        }
        $v = Validator::make($request->all(), [
            'seconds' => 'nullable|integer|min:0|max:100000', 'usage' => 'nullable|array|max:2000', 'transcript' => 'nullable|array|max:2000',
        ]);
        if ($v->fails()) {
            return $this->invalid($v);
        }
        if ($session->status === AssistantSession::OPEN) {
            $this->conversation->end($session, (int) $request->input('seconds', 0), (array) $request->input('usage', []), (array) $request->input('transcript', []));
        }

        return response()->json(['success' => true, 'status' => $session->fresh()->status]);
    }

    /**
     * v2: the recording of a customer → team call (both voices, multipart `audio`), after /end; idempotent; 72 hours. A text
     * chat has nothing to record (409 no_call). See voice-lab/SPEC-team-calls-v2.md «As built» A.
     */
    public function recording(Request $request, string $id): JsonResponse
    {
        $session = $this->session($request, $id, false);
        if ($session instanceof JsonResponse) {
            return $session;
        }
        $v = Validator::make($request->all(), ['audio' => 'required|file|max:20480']);
        if ($v->fails()) {
            return $this->invalid($v);
        }
        if ($session->mode !== 'call' || $session->status === AssistantSession::REFUSED) {
            return $this->fail(409, 'no_call', 'Nothing to record.');
        }
        [$status, $body] = app(\App\Services\SupportAssistant\AssistantRecordings::class)->store($session, $request->file('audio'), $session->created_at);

        return response()->json($body, $status);
    }

    public function handoff(Request $request, string $id): JsonResponse
    {
        $session = $this->session($request, $id, false);
        if ($session instanceof JsonResponse) {
            return $session;
        }
        $h = $session->status === AssistantSession::REFUSED ? null : $this->tools->handoff($session);
        if ($h === null) {
            return $this->fail(409, 'not_confirmed', 'The order was not confirmed yet.');
        }
        if (isset($h['error'])) {
            return $this->fail(409, $h['error'], 'Something in the cart is no longer available.');
        }

        return response()->json(['success' => true] + $h);
    }

    /* ------------------------------------------------------------------ helpers */

    private function customer(Request $request): ?OtlopUser
    {
        $u = $request->user();

        return $u instanceof OtlopUser ? $u : null;
    }

    private function session(Request $request, string $id, bool $mustBeOpen = true): AssistantSession|JsonResponse
    {
        $user = $this->customer($request);
        $session = $user && preg_match('/^[0-9a-f-]{36}$/i', $id) ? AssistantSession::whereKey($id)->where('user_id', $user->id)->first() : null;
        if (! $session) {
            return $this->fail(404, 'not_found', 'Session not found.');
        }
        if ($mustBeOpen && ! $session->isUsable()) {
            return $this->fail(410, 'session_closed', 'This conversation has ended.');
        }
        // the switch or the allowlist was turned off mid-conversation: stop using Google for it
        if ($mustBeOpen && ! $this->settings->enabledFor((int) $user->id)) {
            return $this->fail(403, 'not_enabled', 'الخدمة مش متاحة لحسابك توا.');
        }

        return $session;
    }

    private function invalid($v): JsonResponse
    {
        return response()->json(['success' => false, 'reason' => 'invalid', 'message' => $v->errors()->first(), 'errors' => $v->errors()], 422);
    }

    private function fail(int $status, string $reason, string $message): JsonResponse
    {
        return response()->json(['success' => false, 'reason' => $reason, 'message' => $message], $status);
    }
}
