<?php

namespace App\Domains\Ai\Speech;

use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * ChatFlex's own voice: the open-source Chatterbox model (MIT licence) served
 * by services/voice, wherever it is hosted. Feelings map to how expressive the
 * voice is.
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

    public function available(): bool
    {
        $url = config('chatflex.speech.chatterbox.url');
        $token = config('chatflex.speech.chatterbox.token');

        // HTTPS, or plain HTTP only when the service runs on this same machine.
        $secure = is_string($url) && (preg_match('#^https://[^\s/?\#]+(/[^\s?\#]*)?$#', $url) === 1
            || preg_match('#^http://(127\.0\.0\.1|localhost)(:\d{2,5})?(/[^\s?\#]*)?$#', $url) === 1);

        return $secure
            && is_string($token) && strlen(trim($token)) >= 24;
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
        $response = Http::withToken((string) config('chatflex.speech.chatterbox.token'))
            ->withHeaders(['User-Agent' => 'ChatFlex'])
            ->acceptJson()->connectTimeout(10)->timeout((int) config('chatflex.speech.chatterbox.timeout', 90))
            ->withOptions(['allow_redirects' => false])
            ->post(rtrim((string) config('chatflex.speech.chatterbox.url'), '/').'/synthesize', [
                'text' => $text, 'voice' => $this->voice(), 'tone' => in_array($tone, ['warm', 'happy', 'sad', 'calm'], true) ? $tone : 'warm',
            ]);
        $audio = $response->body();
        if (! $response->successful() || $audio === '' || strlen($audio) > self::MAX_AUDIO_BYTES) {
            throw new RuntimeException('Speech generation failed.', $response->status());
        }
        if (strlen($audio) < 44 || ! str_starts_with($audio, 'RIFF') || substr($audio, 8, 4) !== 'WAVE') {
            throw new RuntimeException('Unexpected speech audio format.');
        }

        return $audio;
    }
}
