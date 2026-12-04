<?php

namespace App\Domains\Ai\Speech;

use Illuminate\Http\Client\Response;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * Gemini speech follows a spoken style prompt, so it can sound happy, sad or calm.
 * Free-tier content may be used by Google to improve its products.
 *
 * When the main model hits its free-tier rate limit (429) the lighter TTS model
 * takes over, and a limited model is skipped for a minute so we don't keep
 * knocking. If both are limited the app falls back to the phone's own voice.
 */
final class GeminiSpeech implements SpeechSynthesizer
{
    public const MODEL = 'gemini-3.8-flash-tts';

    public const VOICE = 'Fola';

    public const FALLBACK_MODEL = 'gemini-3.8-flash-lite-tts';

    public const PROFILE = 'gemini-fola-v2';

    public const LIMITED_SECONDS = 60;

    public const MAX_CHARACTERS = 1600;

    public const MAX_AUDIO_BYTES = 4194304;

    public const ENDPOINT = 'https://generativelanguage.googleapis.com/v1beta/models/'.self::MODEL.':generateContent';

    public const FALLBACK_ENDPOINT = 'https://generativelanguage.googleapis.com/v1beta/models/'.self::FALLBACK_MODEL.':generateContent';

    /** Who is speaking: a real Libyan on the phone, not a newsreader. */
    private const PERSONA = 'You are a young Libyan from Tripoli talking to a friend on the phone. '
        .'Use a natural Libyan (Tripolitanian) Arabic accent and rhythm, never formal Modern Standard Arabic or a newsreader voice. '
        .'Sound like a real person: relaxed pace, natural pauses and breaths, light emphasis on the important words.';

    private const STYLES = [
        'warm' => 'Speak warmly and naturally, like a friendly Libyan person chatting',
        'happy' => 'Speak cheerfully with a smile, genuinely happy for the listener, like a friendly Libyan person',
        'sad' => 'Speak softly and gently with real empathy, a little slower, like a caring Libyan friend',
        'calm' => 'Speak calmly and reassuringly, slowly and gently, like a patient Libyan friend',
    ];

    public function profile(): string
    {
        return self::PROFILE;
    }

    public function voice(): string
    {
        return self::VOICE;
    }

    public function mimeType(): string
    {
        return 'audio/wav';
    }

    public function available(): bool
    {
        return config('chatflex.speech.gemini.free_project_confirmed')
            && is_string(config('chatflex.speech.gemini.key'))
            && trim(config('chatflex.speech.gemini.key')) !== '';
    }

    public function render(string $text, string $tone = 'warm'): string
    {
        if (! $this->available()) {
            throw new RuntimeException('Speech generation is unavailable.');
        }
        $response = null;
        foreach ([self::MODEL => self::ENDPOINT, self::FALLBACK_MODEL => self::FALLBACK_ENDPOINT] as $model => $endpoint) {
            if (Cache::has($this->limitedKey($model))) {
                continue;
            }
            $response = $this->request($endpoint, $text, $tone);
            if ($response->status() !== 429) {
                break;
            }
            Cache::put($this->limitedKey($model), true, self::LIMITED_SECONDS);
        }
        if ($response === null) {
            throw new RuntimeException('Speech generation is rate limited.', 429);
        }
        if (! $response->successful() || strlen($response->body()) > 6500000) {
            throw new RuntimeException('Speech generation failed.', $response->status());
        }
        $parts = $response->json('candidates.0.content.parts');
        if (! is_array($parts)) {
            throw new RuntimeException('Speech response contained no audio.');
        }
        $pcm = '';
        $rate = null;
        foreach ($parts as $part) {
            $data = $part['inlineData'] ?? null;
            if (! is_array($data) || ! is_string($data['data'] ?? null) || ! is_string($data['mimeType'] ?? null)) {
                throw new RuntimeException('Unexpected speech audio format.');
            }
            $bytes = base64_decode($data['data'], true);
            if ($bytes === false) {
                throw new RuntimeException('Invalid speech audio.');
            }
            if (preg_match('/^audio\/(?:x-)?wav$/i', $data['mimeType'])) {
                // Newer TTS models answer with a whole WAV file instead of raw PCM.
                [$chunkRate, $bytes] = self::pcmFromWav($bytes);
            } elseif (preg_match('/^audio\/L16;(?:codec=pcm;)?rate=(16000|22050|24000|44100|48000)$/i', $data['mimeType'], $match)) {
                $chunkRate = (int) $match[1];
            } else {
                throw new RuntimeException('Unexpected speech audio format.');
            }
            if ($rate !== null && $rate !== $chunkRate) {
                throw new RuntimeException('Inconsistent speech audio format.');
            }
            $rate = $chunkRate;
            if (strlen($bytes) % 2 !== 0) {
                throw new RuntimeException('Invalid speech audio.');
            }
            $pcm .= $bytes;
            if (strlen($pcm) > self::MAX_AUDIO_BYTES - 44) {
                throw new RuntimeException('Speech audio exceeded the limit.');
            }
        }
        if ($pcm === '' || $rate === null) {
            throw new RuntimeException('Empty speech audio.');
        }
        $length = strlen($pcm);

        return 'RIFF'.pack('V', 36 + $length).'WAVEfmt '.pack('VvvVVvv', 16, 1, 1, $rate, $rate * 2, 2, 16)
            .'data'.pack('V', $length).$pcm;
    }

    private function request(string $endpoint, string $text, string $tone): Response
    {
        return Http::withHeaders(['x-goog-api-key' => config('chatflex.speech.gemini.key')])
            ->acceptJson()->connectTimeout(5)->timeout(45)->withOptions(['allow_redirects' => false,
                'on_headers' => function ($response): void {
                    if ((int) $response->getHeaderLine('Content-Length') > 6500000) {
                        throw new RuntimeException('Speech response exceeded the limit.');
                    }
                },
            ])->post($endpoint, [
                'contents' => [['role' => 'user', 'parts' => [['text' => self::PERSONA.' '
                    .(self::STYLES[$tone] ?? self::STYLES['warm']).", in Libyan Arabic dialect:\n## Transcript:\n".$text]]]],
                'generationConfig' => ['temperature' => 1, 'maxOutputTokens' => 2048,
                    'responseModalities' => ['AUDIO'],
                    'speechConfig' => ['voiceConfig' => ['prebuiltVoiceConfig' => ['voiceName' => self::VOICE]]],
                ],
            ]);
    }

    /**
     * The 16-bit mono PCM samples and sample rate inside a WAV file.
     *
     * @return array{0: int, 1: string}
     */
    private static function pcmFromWav(string $wav): array
    {
        if (strlen($wav) < 44 || substr($wav, 0, 4) !== 'RIFF' || substr($wav, 8, 4) !== 'WAVE') {
            throw new RuntimeException('Invalid speech audio.');
        }
        $rate = null;
        $offset = 12;
        while ($offset + 8 <= strlen($wav)) {
            $id = substr($wav, $offset, 4);
            $size = unpack('V', substr($wav, $offset + 4, 4))[1];
            $body = $offset + 8;
            if ($id === 'fmt ') {
                if ($size < 16 || $body + 16 > strlen($wav)) {
                    throw new RuntimeException('Invalid speech audio.');
                }
                $format = unpack('vcodec/vchannels/Vrate/Vbytes/valign/vbits', substr($wav, $body, 16));
                if ($format['codec'] !== 1 || $format['channels'] !== 1 || $format['bits'] !== 16
                    || ! in_array($format['rate'], [16000, 22050, 24000, 44100, 48000], true)) {
                    throw new RuntimeException('Unexpected speech audio format.');
                }
                $rate = $format['rate'];
            } elseif ($id === 'data') {
                if ($rate === null) {
                    throw new RuntimeException('Invalid speech audio.');
                }

                // Streamed WAVs may leave the size unset; take what is there.
                return [$rate, substr($wav, $body, min($size, strlen($wav) - $body))];
            }
            $offset = $body + $size + ($size % 2);
        }

        throw new RuntimeException('Invalid speech audio.');
    }

    private function limitedKey(string $model): string
    {
        return 'gemini-tts-limited:'.$model;
    }
}
