<?php

namespace App\Domains\Ai\Speech;

use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * Azure neural voices include real Libyan Arabic speakers (ar-LY-ImanNeural,
 * ar-LY-OmarNeural). The free F0 tier covers 0.5M characters a month.
 */
final class AzureSpeech implements SpeechSynthesizer
{
    public const MAX_AUDIO_BYTES = 4194304;

    public function profile(): string
    {
        return 'azure-'.$this->voice().'-v1';
    }

    public function voice(): string
    {
        $voice = (string) config('chatflex.speech.azure.voice', 'ar-LY-ImanNeural');

        return preg_match('/^[a-z]{2,3}-[A-Z]{2}-[A-Za-z]+Neural$/', $voice) ? $voice : 'ar-LY-ImanNeural';
    }

    public function available(): bool
    {
        $key = config('chatflex.speech.azure.key');
        $region = config('chatflex.speech.azure.region');

        return is_string($key) && trim($key) !== '' && is_string($region) && preg_match('/^[a-z0-9]{3,32}$/', $region) === 1;
    }

    public function mimeType(): string
    {
        return 'audio/wav';
    }

    public function endpoint(): string
    {
        return 'https://'.config('chatflex.speech.azure.region').'.tts.speech.microsoft.com/cognitiveservices/v1';
    }

    public function ssml(string $text, string $tone): string
    {
        [$rate, $pitch] = match ($tone) {
            'happy' => ['+4%', '+6%'],
            'sad' => ['-10%', '-6%'],
            'calm', 'story' => ['-8%', '-2%'],
            default => ['-2%', '+0%'],
        };
        $voice = $this->voice();
        $lang = substr($voice, 0, 5);
        $body = htmlspecialchars($text, ENT_XML1 | ENT_QUOTES, 'UTF-8');

        return "<speak version=\"1.0\" xmlns=\"http://www.w3.org/2001/10/synthesis\" xml:lang=\"{$lang}\">"
            ."<voice name=\"{$voice}\"><prosody rate=\"{$rate}\" pitch=\"{$pitch}\">{$body}</prosody></voice></speak>";
    }

    public function render(string $text, string $tone = 'warm'): string
    {
        if (! $this->available()) {
            throw new RuntimeException('Speech generation is unavailable.');
        }
        $response = Http::withHeaders([
            'Ocp-Apim-Subscription-Key' => config('chatflex.speech.azure.key'),
            'X-Microsoft-OutputFormat' => 'riff-24khz-16bit-mono-pcm',
            'User-Agent' => 'ChatFlex',
        ])->withBody($this->ssml($text, $tone), 'application/ssml+xml')
            ->connectTimeout(5)->timeout(30)->withOptions(['allow_redirects' => false])
            ->post($this->endpoint());
        $audio = $response->body();
        if (! $response->successful() || $audio === '' || strlen($audio) > self::MAX_AUDIO_BYTES) {
            throw new RuntimeException('Speech generation failed.', $response->status());
        }
        // Plain WAV, so the app can read loudness to move the octopus's mouth.
        if (strlen($audio) < 44 || ! str_starts_with($audio, 'RIFF') || substr($audio, 8, 4) !== 'WAVE') {
            throw new RuntimeException('Unexpected speech audio format.');
        }

        return $audio;
    }
}
