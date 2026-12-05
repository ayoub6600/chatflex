<?php

namespace App\Domains\Ai\Live;

use App\Domains\Teaching\DialectTeacher;
use App\Domains\Teaching\LibyanDialect;
use App\Models\User;
use Illuminate\Support\Facades\Http;
use stdClass;
use Throwable;

/**
 * Gemini Live voice calls. The phone talks to Google directly over a WebSocket with a
 * single-use token; the whole setup (prompt, voice, voice detection) is locked inside
 * that token, so a modified app can't change it, and the key never leaves the server.
 *
 * On the free AI Studio tier Google may use the content to improve its products, so
 * until billing is on only the owner and the listed testers may call.
 */
final class LiveCalls
{
    public function __construct(private DialectTeacher $teacher) {}

    public function key(): string
    {
        return trim((string) config('chatflex.speech.gemini.key', ''));
    }

    public function configured(): bool
    {
        return (bool) config('chatflex.live.enabled') && $this->key() !== '';
    }

    /** Whether this account may place a live call at all (before minutes and daily limits). */
    public function allowed(User $user): bool
    {
        if (! $this->configured()) {
            return false;
        }
        if ($user->is_admin || config('chatflex.live.paid_key')) {
            return true;
        }
        $emails = array_filter(array_map(fn ($email) => mb_strtolower(trim($email)), explode(',', (string) config('chatflex.live.allow_emails', ''))));

        return is_string($user->email) && in_array(mb_strtolower($user->email), $emails, true);
    }

    /**
     * The setup locked into the token. Objects stay objects ({}), or Google refuses it.
     *
     * @return array<string, mixed>
     */
    public function setup(User $user, bool $withInputConfig = true): array
    {
        $name = trim((string) $user->name);
        $setup = [
            'model' => 'models/'.config('chatflex.live.model'),
            'generationConfig' => [
                'responseModalities' => ['AUDIO'],
                'speechConfig' => ['voiceConfig' => ['prebuiltVoiceConfig' => ['voiceName' => (string) config('chatflex.live.voice')]]],
            ],
            'systemInstruction' => ['parts' => [['text' => $this->instructions($name)]]],
            'outputAudioTranscription' => new stdClass,
        ];
        if ($withInputConfig) {
            $setup['realtimeInputConfig'] = ['automaticActivityDetection' => [
                'startOfSpeechSensitivity' => 'START_SENSITIVITY_HIGH',
                'endOfSpeechSensitivity' => 'END_SENSITIVITY_LOW',
                'silenceDurationMs' => 800,
            ]];
            $setup['inputAudioTranscription'] = ['languageCodes' => ['ar', 'en']];
        } else {
            $setup['inputAudioTranscription'] = new stdClass;
        }

        return $setup;
    }

    /**
     * A single-use token with the setup locked in. Should Google refuse the voice-detection
     * fields (400), asks once more without them. Returns the setup actually locked: the app
     * must send exactly that one.
     *
     * @return array{token: ?string, setup: array<string, mixed>, status: int}
     */
    public function token(User $user, int $seconds): array
    {
        $setup = $this->setup($user);
        [$status, $token] = $this->request($setup, $seconds);
        if ($token === null && $status === 400) {
            $setup = $this->setup($user, false);
            [$status, $token] = $this->request($setup, $seconds);
        }

        return ['token' => $token, 'setup' => $setup, 'status' => $status];
    }

    /** @return array{0: int, 1: ?string} */
    private function request(array $setup, int $seconds): array
    {
        $now = time();
        try {
            $response = Http::withHeaders(['x-goog-api-key' => $this->key()])
                ->acceptJson()->asJson()->connectTimeout(5)->timeout(20)->withOptions(['allow_redirects' => false])
                ->post(config('chatflex.live.base_url').'/v1beta/auth_tokens', [
                    'uses' => 1,
                    'expireTime' => gmdate('Y-m-d\TH:i:s\Z', $now + $seconds + 60),
                    'newSessionExpireTime' => gmdate('Y-m-d\TH:i:s\Z', $now + 60),
                    'bidiGenerateContentSetup' => $setup,
                ]);
        } catch (Throwable) {
            return [0, null];
        }
        $name = $response->json('name');

        return [$response->status(), $response->successful() && is_string($name) && $name !== '' ? $name : null];
    }

    private function instructions(string $name): string
    {
        return $this->teacher->instructions([], [], null, $this->teacher->rules(), liveCall: true)
            ."\nهذي مكالمة صوتية مباشرة. أنت تسمع وتحكي بصوتك.\n"
            .'- ابدأ أنت المكالمة بتحية قصيرة دافية'.($name !== '' ? ' وناده باسمه ('.mb_substr($name, 0, 40).')' : '')
            ."، وبعدها اسأله كيف تقدر تعاونه.\n"
            ."- ردودك قصيرة: جملة أو جملتين، كأنك تحكي مع صاحبك في التلفون. لو يحتاج تفاصيل هلبة، قوله إنك تقدر تكتبهاله في الدردشة.\n"
            .'- '.LibyanDialect::VOICE_GUIDE."\n"
            ."- لو قاطعك، وقف واسمعه. ولو ما سمعتش كويس، قوله «ما سمعتكش مزبوط، عاودها؟».\n"
            ."- ما تقراش رموز ولا روابط ولا قوائم.\n";
    }
}
