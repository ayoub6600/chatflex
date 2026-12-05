<?php

namespace App\Services\SupportAssistant;

use App\Models\AssistantSession;
use App\Models\OtlopUser;
use Carbon\Carbon;
use Illuminate\Support\Facades\Cache;

/**
 * Starting a conversation (allowlist, daily caps, the persona, a live token or the first text greeting), the text-mode turn
 * loop (generateContent with function calling, at most 6 tool rounds) and closing a session with what the app reports.
 * Every method returns [http status, body]; Google failures become 4xx JSON (Cloudflare replaces 5xx bodies).
 */
class AssistantConversation
{
    public const MAX_TOOL_ROUNDS = 6;

    private const MAX_CONTENTS = 80;

    public function __construct(
        private readonly AssistantSettings $settings,
        private readonly AssistantPrompt $prompt,
        private readonly AssistantTools $tools,
        private readonly GeminiClient $gemini,
        private readonly ?AssistantTransfer $transfer = null,
    ) {
    }

    public static function dayStart(?string $date = null): Carbon
    {
        $tz = (string) config('otlop.timezone', 'Africa/Tripoli');

        return ($date ? Carbon::parse($date, $tz) : Carbon::now($tz))->startOfDay()->utc();
    }

    public static function publicAgent(array $a): array
    {
        return ['id' => $a['id'], 'name' => $a['name'], 'gender' => $a['gender'], 'photo_url' => $a['photo_url'] ?? null, 'style' => $a['style'] ?? ''];
    }

    /** A chat paused less than this long ago continues as the same conversation (no new greeting). */
    public const RESUME_MINUTES = 60;

    /** @return array{0: int, 1: array} */
    public function start(OtlopUser $user, string $agentId, string $mode, ?float $lat, ?float $lng, ?int $zoneId, bool $resume = false, ?string $platform = null, ?string $transferFrom = null): array
    {
        $blind = (bool) $user->blind_mode;
        if (! $this->settings->enabledFor((int) $user->id)) {
            return [403, ['success' => false, 'reason' => 'not_enabled', 'message' => 'الخدمة مش متاحة لحسابك توا.']];
        }
        $agent = $this->settings->agent($agentId);
        if (! $agent) {
            return [404, ['success' => false, 'reason' => 'agent_not_found', 'message' => 'الموظف مش موجود.']];
        }
        // «نبي نكلم ريم»: the hand-over transfer_to recorded for this customer and this colleague (10 minutes, once)
        $from = null;
        if ($transferFrom !== null) {
            [$from, $why] = ($this->transfer ?? app(AssistantTransfer::class))->claimable($user, $transferFrom, $agent['id']);
            if ($why !== null) {
                return [409, ['success' => false, 'reason' => $why, 'message' => 'التحويل مش متاح توا، كمّل مع نفس الموظف ولا اختار واحد من الفريق.']];
            }
            $resume = false;
        }
        if ($mode === 'text' && $resume) {
            $open = AssistantSession::where('user_id', $user->id)->where('agent_id', $agent['id'])->where('mode', 'text')
                ->where('status', AssistantSession::OPEN)->where('updated_at', '>=', now()->subMinutes(self::RESUME_MINUTES))->latest('updated_at')->first();
            if ($open && $open->isUsable()) {
                return [200, ['success' => true, 'session_id' => $open->id, 'mode' => 'text', 'agent' => self::publicAgent($agent),
                    'call' => null, 'greeting' => null, 'reply' => null, 'resumed' => true, 'blind_mode' => $blind]];
            }
        }
        $s = $this->settings->get();

        $session = Cache::lock('assistant:start', 5)->block(5, function () use ($user, $agent, $mode, $lat, $lng, $zoneId, $s, $platform) {
            $since = self::dayStart();
            $mine = AssistantSession::where('user_id', $user->id)->where('created_at', '>=', $since)->where('status', '!=', AssistantSession::REFUSED)->count();
            $all = AssistantSession::where('created_at', '>=', $since)->where('status', '!=', AssistantSession::REFUSED)->count();
            $refusal = $mine >= $s['per_user_daily_sessions'] ? 'user_cap' : ($all >= $s['global_daily_sessions'] ? 'global_cap' : null);

            return AssistantSession::create([
                'user_id' => $user->id, 'agent_id' => $agent['id'], 'agent_name' => mb_substr($agent['name'], 0, 40), 'mode' => $mode,
                'status' => $refusal ? AssistantSession::REFUSED : AssistantSession::OPEN, 'error' => $refusal,
                'cart' => AssistantTools::initialCart($lat, $lng, $zoneId, $platform),
            ]);
        });
        if ($session->status === AssistantSession::REFUSED) {
            return [429, ['success' => false, 'reason' => 'daily_limit', 'message' => 'كملت محادثات اليوم، جرّب بكرة إن شاء الله.']];
        }
        if ($from !== null) {
            // the cart, the address, the payment and the phone's context move over; the old chat closes (a call's own end comes from the phone)
            $carry = array_intersect_key((array) $from->cart, array_flip(['lines', 'budget', 'mode', 'address', 'payment', 'ctx']));
            $carry['ctx'] = array_merge((array) ($from->cart['ctx'] ?? []), array_filter((array) ($session->cart['ctx'] ?? []), fn ($v) => $v !== null));
            $session->cart = $carry + ['confirmed' => false, 'log' => [], 'transferred_from' => ['session_id' => $from->id, 'agent' => $from->agent_name,
                'summary' => (string) ($from->cart['transfer']['summary'] ?? '')]] + AssistantTools::initialCart(null, null, null);
            $session->save();
            $old = $from->cart;
            $old['transfer']['used_by'] = $session->id;
            $from->cart = $old;
            if ($from->mode === 'text' && $from->status === AssistantSession::OPEN) {
                $from->status = AssistantSession::ENDED;
                $from->ended_at = now();
                $from->error = 'transferred';
            }
            $from->save();
        }
        $kickoff = $from !== null
            ? $this->prompt->transferKickoff($user, $agent, $from, $this->tools->summary($session, ($session->cart ?? []) + AssistantTools::initialCart(null, null, null), false))
            : $this->prompt->kickoff($lat !== null && $lng !== null, $user, $agent, $mode === 'call');

        if ($mode === 'call') {
            $setup = $this->prompt->liveSetup($agent, $user, $s['live_model'], $session->id);
            [$status, $token, $error, $setup] = $this->gemini->liveTokenFor($setup, $s['call_max_seconds']);
            if ($token === null) {
                return $this->refuse($session, $status, $error);
            }

            return [200, ['success' => true, 'session_id' => $session->id, 'mode' => 'call', 'agent' => self::publicAgent($agent),
                'call' => ['token' => $token, 'ws_url' => (string) config('support_assistant.ws_url'), 'setup' => $setup, 'max_seconds' => $s['call_max_seconds']],
                'greeting' => $kickoff, 'reply' => null, 'blind_mode' => $blind, 'transferred_from' => $from?->id,
                // v2: record both voices and upload to POST assistant/sessions/{id}/recording after /end
                'record' => true]];
        }

        $contents = [['role' => 'user', 'parts' => [['text' => $kickoff]]]];
        $r = $this->loop($session, $user, $agent, $contents);
        if (isset($r['error'])) {
            return $this->refuse($session, $r['status'], $r['error']);
        }

        return [200, ['success' => true, 'session_id' => $session->id, 'mode' => 'text', 'agent' => self::publicAgent($agent),
            'call' => null, 'greeting' => null, 'reply' => $r['reply'], 'blind_mode' => $blind, 'transferred_from' => $from?->id]];
    }

    /**
     * One text-mode customer message (typed, or a voice note the model listens to). @return array{0: int, 1: array}
     */
    public function message(AssistantSession $session, OtlopUser $user, ?string $text, ?string $audio, ?string $mime): array
    {
        $agent = $this->settings->agent($session->agent_id) ?? collect($this->settings->get()['team'])->firstWhere('id', $session->agent_id);
        if (! $agent) {
            return [404, ['success' => false, 'reason' => 'agent_not_found', 'message' => 'الموظف مش موجود.']];
        }
        $contents = $session->messages ?? [];
        $parts = [];
        if ($audio !== null) {
            $parts[] = ['inlineData' => ['mimeType' => $mime, 'data' => $audio]];
            $parts[] = ['text' => '(رسالة صوتية من الزبون)'];
        }
        if ($text !== null && $text !== '') {
            $parts[] = ['text' => $text];
        }
        $contents[] = ['role' => 'user', 'parts' => $parts];
        $voiceAt = $audio !== null ? count($contents) - 1 : null;
        $cardsBefore = count($session->cart['cards'] ?? []);
        $transferBefore = $session->cart['transfer']['at'] ?? null;
        $displayBefore = $session->cart['display']['at'] ?? null;

        $r = $this->loop($session, $user, $agent, $contents, $voiceAt);
        if (isset($r['error'])) {
            $session->save();

            return [$r['status'] === 429 ? 429 : 424, ['success' => false, 'reason' => $r['status'] === 429 ? 'google_busy' : 'google_error',
                'message' => 'صار مشكل في الاتصال، عاود بعد شوية.']];
        }
        $cart = $this->tools->summary($session, ($session->cart ?? []) + AssistantTools::initialCart(null, null, null), false);
        $fresh = $session->fresh();
        $cards = array_values((array) ($fresh->cart['cards'] ?? []));
        $t = $fresh->cart['transfer'] ?? null;
        // «نبي نكلم ريم» in a chat: the app switches the chat to that colleague with POST /sessions {transfer_from}
        $transfer = is_array($t) && ($t['at'] ?? null) !== $transferBefore && empty($t['used_by'])
            ? ['agent_id' => $t['to'], 'agent_name' => $t['to_name'], 'from_session_id' => $session->id] : null;

        return [200, ['success' => true, 'reply' => $r['reply'], 'cart' => $cart, 'handoff' => $r['handoff'] ? $this->tools->handoff($session->fresh()) : null,
            // a rest house booked in this chat: the app offers «شوف الحجز»
            'rental_booking_id' => $session->fresh()->cart['rental']['booking_id'] ?? null,
            // a card bought by voice in this message («وضع الكفيف»): the app reveals it with POST /api/cards/purchases/{id}/reveal
            'card_sale_id' => count($cards) > $cardsBefore ? (string) ($cards[count($cards) - 1]['sale_id'] ?? '') : null,
            'transfer' => $transfer,
            // photos the agent put on the screen in this message (show_on_screen): {type:'photos', kind, items:[…]}
            'display' => ($d = $fresh->cart['display'] ?? null) && ($d['at'] ?? null) !== $displayBefore ? ($d['display'] ?? null) : null]];
    }

    /**
     * generateContent with the tools, answering every functionCall with a functionResponse, until the model replies in text.
     * The model's own content is kept exactly as returned (thought signatures included), as Gemini requires.
     *
     * @return array{reply?: string, handoff?: bool, error?: string, status?: int}
     */
    private function loop(AssistantSession $session, OtlopUser $user, array $agent, array $contents, ?int $voiceAt = null): array
    {
        $model = $this->settings->get()['text_model'];
        $system = $this->prompt->system($agent, $user, 'text', $session->id);
        $handoff = false;
        $reply = '';
        for ($round = 0; $round <= self::MAX_TOOL_ROUNDS; $round++) {
            [$status, $j] = $this->gemini->generate($model, [
                'systemInstruction' => ['parts' => [['text' => $system]]],
                'contents' => $contents,
                'tools' => $this->prompt->tools(),
                'toolConfig' => ['functionCallingConfig' => ['mode' => 'AUTO']],
            ]);
            $this->addUsage($session, $j['usageMetadata'] ?? null);
            if ($status !== 200) {
                $this->keep($session, $contents, $voiceAt);

                return ['error' => GeminiClient::errorText($j), 'status' => $status];
            }
            $content = $j['candidates'][0]['content'] ?? null;
            if (! is_array($content) || empty($content['parts'])) {
                $reply = 'سامحني، ما فهمتش كويس. تعاود؟';
                break;
            }
            $contents[] = $content = GeminiClient::modelContent($content);
            $calls = array_values(array_filter($content['parts'], fn ($p) => isset($p['functionCall']['name'])));
            $reply = trim(implode('', array_map(fn ($p) => empty($p['thought']) ? (string) ($p['text'] ?? '') : '', $content['parts'])));
            if ($calls === []) {
                break;
            }
            if ($round === self::MAX_TOOL_ROUNDS) {
                $reply = $reply !== '' ? $reply : 'لحظة بس، عاود قولي شن تبّي بالضبط؟';
                break;
            }
            $responses = [];
            foreach ($calls as $p) {
                $fc = $p['functionCall'];
                $result = $this->tools->run($session, (string) $fc['name'], is_array($fc['args'] ?? null) ? $fc['args'] : []);
                if ($fc['name'] === 'confirm_order' && ! empty($result['ok'])) {
                    $handoff = true;
                }
                // «شوف على شاشتك»: the photos are for the phone (the message answer's `display`), the model gets say + items
                $fr = ['name' => (string) $fc['name'], 'response' => array_diff_key($result, ['display' => true])];
                if (isset($fc['id'])) {
                    $fr['id'] = $fc['id'];
                }
                $responses[] = ['functionResponse' => $fr];
            }
            $contents[] = ['role' => 'user', 'parts' => $responses];
        }
        if ($reply === '') {
            $reply = 'تمام.';
        }
        $this->keep($session, $contents, $voiceAt);

        return ['reply' => mb_substr(AssistantPrompt::libyan($reply), 0, 2000), 'handoff' => $handoff];
    }

    /** Saves the history: a voice note is replaced by a marker (no audio is stored), the oldest turns go past 80. */
    private function keep(AssistantSession $session, array $contents, ?int $voiceAt): void
    {
        if ($voiceAt !== null && isset($contents[$voiceAt])) {
            $contents[$voiceAt]['parts'] = array_values(array_filter($contents[$voiceAt]['parts'], fn ($p) => ! isset($p['inlineData'])));
        }
        while (count($contents) > self::MAX_CONTENTS) {
            // drop from the second entry up to the next plain customer message, so call/response pairs stay together
            $cut = 1;
            do {
                $cut++;
            } while ($cut < count($contents) && ! ($contents[$cut]['role'] === 'user' && isset($contents[$cut]['parts'][0]['text'])));
            array_splice($contents, 1, $cut - 1);
        }
        $session->messages = $contents;
        $session->save();
    }

    private function addUsage(AssistantSession $session, mixed $u): void
    {
        if (! is_array($u)) {
            return;
        }
        $session->prompt_tokens += (int) ($u['promptTokenCount'] ?? 0);
        $session->response_tokens += (int) ($u['candidatesTokenCount'] ?? 0) + (int) ($u['thoughtsTokenCount'] ?? 0);
        foreach ((array) ($u['promptTokensDetails'] ?? []) as $d) {
            if (($d['modality'] ?? '') === 'AUDIO') {
                $session->audio_in_tokens += (int) ($d['tokenCount'] ?? 0);
            }
        }
    }

    /** @return array{0: int, 1: array} */
    private function refuse(AssistantSession $session, int $status, ?string $error): array
    {
        $session->update(['status' => AssistantSession::REFUSED, 'error' => mb_substr('google_' . $status . ($error ? ': ' . $error : ''), 0, 160), 'ended_at' => now()]);
        if ($status === 429) {
            return [429, ['success' => false, 'reason' => 'google_busy', 'message' => 'الفريق مشغول شوية، جرّب بعد دقيقة.']];
        }

        return [424, ['success' => false, 'reason' => 'google_error', 'status' => $status, 'message' => 'ما قدرناش نوصلوا للفريق توا، جرّب بعد شوية.']];
    }

    /**
     * The customer's earlier conversations with this agent (newest last), for the chat screen: what each side said, as text.
     * System notes and tool traffic are left out; a voice note shows as «🎤».
     */
    public function history(OtlopUser $user, ?string $agentId, int $limit = 80): array
    {
        $sessions = AssistantSession::where('user_id', $user->id)->where('status', '!=', AssistantSession::REFUSED)
            ->when($agentId, fn ($q) => $q->where('agent_id', $agentId))
            ->where('created_at', '>=', now()->subDays((int) config('support_assistant.keep_days', 30)))
            ->latest()->limit(20)->get()->reverse()->values();
        $out = [];
        $count = 0;
        foreach ($sessions as $s) {
            $msgs = [];
            if ($s->mode === 'text') {
                foreach ((array) $s->messages as $c) {
                    $role = $c['role'] ?? '';
                    $text = trim(implode('', array_map(fn ($p) => is_array($p) && empty($p['thought']) && isset($p['text']) ? (string) $p['text'] : '', (array) ($c['parts'] ?? []))));
                    if ($text === '' || str_starts_with($text, '(معلومة من النظام')) {
                        continue;
                    }
                    $text = $text === '(رسالة صوتية من الزبون)' ? '🎤' : str_replace('(رسالة صوتية من الزبون)', '🎤', $text);
                    $msgs[] = ['me' => $role === 'user', 'text' => $role === 'user' ? $text : AssistantPrompt::libyan($text)];
                }
            } else {
                foreach ((array) $s->transcript as $t) {
                    $r = $t['role'] ?? '';
                    if (in_array($r, ['u', 'b', 'user', 'agent'], true) && trim((string) ($t['text'] ?? '')) !== '') {
                        $msgs[] = ['me' => in_array($r, ['u', 'user'], true), 'text' => trim((string) $t['text'])];
                    }
                }
            }
            if ($msgs === []) {
                continue;
            }
            $count += count($msgs);
            $out[] = ['id' => $s->id, 'mode' => $s->mode, 'agent' => $s->agent_name, 'started_at' => $s->created_at?->toIso8601String(),
                'open' => $s->mode === 'text' && $s->status === AssistantSession::OPEN && $s->updated_at?->gte(now()->subMinutes(self::RESUME_MINUTES)), 'messages' => $msgs];
        }
        // keep the newest messages within the limit
        while ($count > $limit && count($out) > 1) {
            $count -= count($out[0]['messages']);
            array_shift($out);
        }

        return $out;
    }

    /** Closes a session with what the app measured (call: seconds, Google usage reports, transcript). */
    public function end(AssistantSession $session, int $seconds, array $usage, array $transcript): void
    {
        if ($session->mode === 'text') {
            // closing the chat screen is not the end of the conversation: it stays open, and a chat reopened within
            // RESUME_MINUTES continues it (start with resume); older ones start a new conversation anyway
            $session->forceFill(['seconds' => max((int) $session->seconds, min($seconds, 86400))])->save();

            return;
        }
        $max = (int) $this->settings->get()['call_max_seconds'] + 120;
        $usage = array_values(array_filter($usage, 'is_array'));
        $last = $usage !== [] ? end($usage) : null;
        $data = ['status' => AssistantSession::ENDED, 'ended_at' => now(), 'seconds' => max(0, min($seconds, $session->mode === 'call' ? $max : 86400))];
        if ($session->mode === 'call') {
            $data['usage'] = ['last' => $last, 'reports' => count($usage), 'all' => array_slice($usage, -200)];
            $rows = array_values(array_filter($transcript, 'is_array'));
            // rows as the app sends them: {role: u|b|tool, text, name, args, result}; long values are cut
            $data['transcript'] = array_map(fn ($t) => array_map(fn ($v) => $this->clip($v), array_slice($t, 0, 8, true)), array_slice($rows, 0, 400));
            if (is_array($last)) {
                // usageMetadata is cumulative: the last report is the call's total
                $data['prompt_tokens'] = (int) ($last['promptTokenCount'] ?? 0);
                $data['response_tokens'] = (int) ($last['responseTokenCount'] ?? ($last['candidatesTokenCount'] ?? 0));
                $data['audio_in_tokens'] = $this->modality($last['promptTokensDetails'] ?? [], 'AUDIO');
                $data['audio_out_tokens'] = $this->modality($last['responseTokensDetails'] ?? ($last['candidatesTokensDetails'] ?? []), 'AUDIO');
            }
        }
        $session->update($data);
    }

    private function clip(mixed $v): mixed
    {
        if (is_string($v)) {
            return mb_substr($v, 0, 2000);
        }
        if (is_array($v)) {
            $json = (string) json_encode($v, JSON_UNESCAPED_UNICODE);

            return strlen($json) <= 4000 ? $v : mb_substr($json, 0, 2000);
        }

        return is_scalar($v) || $v === null ? $v : null;
    }

    private function modality(mixed $details, string $m): int
    {
        $n = 0;
        foreach ((array) $details as $d) {
            if (is_array($d) && ($d['modality'] ?? '') === $m) {
                $n += (int) ($d['tokenCount'] ?? 0);
            }
        }

        return $n;
    }
}
