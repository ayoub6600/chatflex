<?php

namespace App\Domains\Ai\Speech;

use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * ChatFlex's own voice: the open-source Chatterbox model (MIT licence) served
 * by services/voice: a GPU (Modal) for paying accounts and the free CPU
 * servers for everyone else. Feelings map to how expressive the voice is.
 */
final class ChatterboxSpeech implements SpeechSynthesizer
{
    public const MAX_AUDIO_BYTES = 8388608;

    public const VOICES = ['female', 'male'];

    public function profile(): string
    {
        return 'chatterbox-'.$this->voice().'-v1';
    }

    public function voice(): string
    {
        $voice = (string) config('chatflex.speech.chatterbox.voice', 'female');

        return in_array($voice, self::VOICES, true) ? $voice : 'female';
    }

    private string $tier = 'premium';

    /**
     * Which servers read the reply: 'premium' (a paying account within its
     * voice minutes) tries the GPU first, 'standard' uses only the free CPU
     * servers. Either way a busy or unreachable server hands over to the next.
     */
    public function forTier(string $tier): self
    {
        $copy = clone $this;
        $copy->tier = $tier === 'standard' ? 'standard' : 'premium';

        return $copy;
    }

    public function tier(): string
    {
        return $this->tier;
    }

    public function available(): bool
    {
        $token = config('chatflex.speech.chatterbox.token');

        return $this->servers() !== [] && is_string($token) && strlen(trim($token)) >= 24;
    }

    /** @return list<string> the servers to try, in order */
    public function servers(): array
    {
        $gpu = self::secure(config('chatflex.speech.chatterbox.url')) ? [rtrim((string) config('chatflex.speech.chatterbox.url'), '/')] : [];
        $pool = array_values(array_unique(array_filter(array_map(
            fn ($url) => self::secure($url) ? rtrim(trim($url), '/') : null,
            explode(',', (string) config('chatflex.speech.chatterbox.standard_urls', '')),
        ))));
        if ($pool !== []) {
            // Take turns between the free servers, and put any that said "busy" a moment ago last.
            $turn = (int) Cache::increment('chatterbox-turn') % count($pool);
            $pool = array_merge(array_slice($pool, $turn), array_slice($pool, 0, $turn));
            usort($pool, fn ($a, $b) => Cache::has(self::busyKey($a)) <=> Cache::has(self::busyKey($b)));
        }
        if ($this->tier === 'standard') {
            // No free servers: the phone's own voice reads it, the GPU is kept for plan minutes.
            return $pool;
        }

        return array_values(array_unique(array_merge($gpu, $pool)));
    }

    /** HTTPS, or plain HTTP only when the service runs on this same machine. */
    private static function secure(mixed $url): bool
    {
        if (! is_string($url)) {
            return false;
        }
        $url = trim($url);

        return preg_match('#^https://[^\s/?\#]+(/[^\s?\#]*)?$#', $url) === 1
            || preg_match('#^http://(127\.0\.0\.1|localhost)(:\d{2,5})?(/[^\s?\#]*)?$#', $url) === 1;
    }

    private static function busyKey(string $url): string
    {
        return 'chatterbox-busy-'.sha1($url);
    }

    public function mimeType(): string
    {
        return 'audio/wav';
    }

    public function render(string $text, string $tone = 'warm'): string
    {
        if (! $this->available()) {
            throw new RuntimeException('Speech generation is unavailable.');
        }
        $failure = null;
        foreach ($this->servers() as $server) {
            try {
                $response = Http::withToken((string) config('chatflex.speech.chatterbox.token'))
                    ->withHeaders(['User-Agent' => 'ChatFlex'])
                    ->acceptJson()->connectTimeout(5)->timeout((int) config('chatflex.speech.chatterbox.timeout', 90))
                    ->withOptions(['allow_redirects' => false])
                    ->post($server.'/synthesize', [
                        'text' => $text, 'voice' => $this->voice(), 'tone' => in_array($tone, ['warm', 'happy', 'sad', 'calm'], true) ? $tone : ($tone === 'story' ? 'calm' : 'warm'),
                    ]);
            } catch (ConnectionException $unreachable) {
                Cache::put(self::busyKey($server), true, 60);
                $failure = new RuntimeException('Speech server unreachable.', 0, $unreachable);

                continue;
            }
            if ($response->status() === 503 || $response->status() === 429 || $response->serverError()) {
                // Busy with its own apps or other replies: let the next server read it.
                Cache::put(self::busyKey($server), true, 15);
                $failure = new RuntimeException('Speech server busy.', $response->status());

                continue;
            }
            $audio = $response->body();
            if (! $response->successful() || $audio === '' || strlen($audio) > self::MAX_AUDIO_BYTES) {
                throw new RuntimeException('Speech generation failed.', $response->status());
            }
            if (strlen($audio) < 44 || ! str_starts_with($audio, 'RIFF') || substr($audio, 8, 4) !== 'WAVE') {
                throw new RuntimeException('Unexpected speech audio format.');
            }

            return $audio;
        }

        throw $failure ?? new RuntimeException('Speech generation failed.');
    }
}
