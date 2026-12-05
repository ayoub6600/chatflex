<?php

namespace App\Services\SupportAssistant;

use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * The two Google calls the server makes: text turns (generateContent) and single-use ephemeral tokens for the live call
 * (auth_tokens, whose bidiGenerateContentSetup locks the whole setup). The key goes only in the x-goog-api-key header; it is
 * never returned, logged or put in a URL. Failures come back as [status, body] (0 = no answer), never as an exception.
 */
class GeminiClient
{
    private function key(): string
    {
        return trim((string) config('support_assistant.key', ''));
    }

    /** @return array{0: int, 1: array} */
    private function post(string $path, array $body): array
    {
        try {
            $r = Http::withHeaders(['x-goog-api-key' => $this->key()])
                ->timeout((int) config('support_assistant.timeout', 25))->connectTimeout(8)
                ->acceptJson()->asJson()
                ->post(rtrim((string) config('support_assistant.base_url'), '/') . $path, $body);
        } catch (Throwable) {
            return [0, []];
        }
        $json = $r->json();

        return [$r->status(), is_array($json) ? $json : []];
    }

    /** POST /v1beta/models/{model}:generateContent. @return array{0: int, 1: array} */
    public function generate(string $model, array $body): array
    {
        // Free tier: the big Flash models often answer 503 "high demand" (or time out). Fall back to the next model
        // in config('support_assistant.text_fallbacks') on 503 / 429 / no answer, so a customer still gets a reply.
        $models = array_values(array_unique(array_filter(array_merge([$model], (array) config('support_assistant.text_fallbacks', [])))));
        $last = [0, []];
        for ($round = 0; $round < 2; $round++) {   // a second pass after a short pause: the free-tier spikes are brief
            if ($round > 0) {
                usleep((int) config('support_assistant.retry_pause_ms', 1200) * 1000);
            }
            foreach ($models as $m) {
                $last = $this->post('/v1beta/models/' . rawurlencode((string) $m) . ':generateContent', $body);
                if (! in_array($last[0], [0, 429, 503], true)) {
                    return $last;
                }
            }
        }

        return $last;
    }

    /** One generateContent on exactly this model (no fallbacks), e.g. speech. @return array{0: int, 1: array} */
    public function generateOnce(string $model, array $body): array
    {
        return $this->post('/v1beta/models/' . rawurlencode($model) . ':generateContent', $body);
    }

    /**
     * A single-use token for one live call; the setup is locked into it. Returns [status, token|null, error message].
     *
     * @return array{0: int, 1: ?string, 2: ?string}
     */
    public function liveToken(array $setup, int $seconds): array
    {
        $now = time();
        [$status, $j] = $this->post('/v1beta/auth_tokens', [
            'uses' => 1,
            'expireTime' => gmdate('Y-m-d\TH:i:s\Z', $now + $seconds + 60),
            'newSessionExpireTime' => gmdate('Y-m-d\TH:i:s\Z', $now + 60),
            'bidiGenerateContentSetup' => $setup,
        ]);
        $token = is_string($j['name'] ?? null) && $j['name'] !== '' ? $j['name'] : null;

        return [$status === 200 && $token ? 200 : ($status === 200 ? 502 : $status), $status === 200 ? $token : null,
            $token ? null : self::errorText($j)];
    }

    /**
     * liveToken() with the phone-line voice detection (AssistantPrompt::inputConfig). Should Google refuse those fields (400),
     * the token is asked once more with the setup the calls used before, so a call never fails because of them. Returns the
     * setup actually locked in the token: the app must send exactly that one.
     *
     * @return array{0: int, 1: ?string, 2: ?string, 3: array}
     */
    public function liveTokenFor(array $setup, int $seconds): array
    {
        [$status, $token, $error] = $this->liveToken($setup, $seconds);
        if ($token === null && $status === 400 && (isset($setup['realtimeInputConfig']) || (is_array($setup['inputAudioTranscription'] ?? null) && ! empty($setup['inputAudioTranscription']['languageCodes'])))) {
            $setup = AssistantPrompt::withoutInputConfig($setup);
            [$status, $token, $error] = $this->liveToken($setup, $seconds);
        }

        return [$status, $token, $error, $setup];
    }

    /**
     * The model's content as it must be sent back next round: JSON decoding turns Google's empty objects ({}) into PHP [],
     * and a functionCall with `args: []` makes Google refuse the whole request (400).
     */
    public static function modelContent(array $content): array
    {
        $content['role'] = 'model';
        foreach ($content['parts'] ?? [] as $i => $p) {
            if (isset($p['functionCall']) && (! isset($p['functionCall']['args']) || $p['functionCall']['args'] === [])) {
                $content['parts'][$i]['functionCall']['args'] = new \stdClass();
            }
        }

        return $content;
    }

    /** Google's own error message, short, with the key scrubbed should it ever be echoed. */
    public static function errorText(array $j): string
    {
        $m = mb_substr((string) ($j['error']['message'] ?? 'no answer'), 0, 150);
        $key = trim((string) config('support_assistant.key', ''));

        return $key !== '' ? str_replace($key, '***', $m) : $m;
    }
}
