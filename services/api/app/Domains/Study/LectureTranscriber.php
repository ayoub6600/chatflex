<?php

namespace App\Domains\Study;

use App\Domains\Ai\Search\WebSearch;
use App\Models\User;
use Illuminate\Support\Facades\Http;
use RuntimeException;
use Throwable;

/**
 * «لخّصلي المحاضرة»: a recorded lecture to text. OpenAI's transcription when its key is set;
 * otherwise Gemini, but only for people allowed on the free Gemini key (same rule as web search,
 * because Google may read free-tier content).
 */
final class LectureTranscriber
{
    public const MAX_BYTES = 25 * 1024 * 1024;

    public function available(User $user): bool
    {
        return $this->openAiKey() !== '' || app(WebSearch::class)->allowed($user);
    }

    /** @return array{text: string, seconds: ?int} */
    public function transcribe(User $user, string $bytes, string $mime, string $name): array
    {
        if ($this->openAiKey() !== '') {
            return $this->openAi($bytes, $name);
        }
        if (app(WebSearch::class)->allowed($user) && strlen($bytes) <= 19 * 1024 * 1024) {
            return $this->gemini($bytes, $mime);
        }
        throw new RuntimeException('lecture_unavailable');
    }

    private function openAi(string $bytes, string $name): array
    {
        try {
            $response = Http::withToken($this->openAiKey())->acceptJson()->connectTimeout(10)->timeout(300)
                ->attach('file', $bytes, $name)
                ->post('https://api.openai.com/v1/audio/transcriptions', [
                    'model' => (string) config('chatflex.study.transcribe_model', 'whisper-1'),
                    'response_format' => 'verbose_json',
                ]);
        } catch (Throwable) {
            throw new RuntimeException('lecture_unreadable');
        }
        $text = trim((string) $response->json('text', ''));
        if (! $response->successful() || $text === '') {
            throw new RuntimeException('lecture_unreadable');
        }
        $seconds = $response->json('duration');

        return ['text' => $text, 'seconds' => is_numeric($seconds) ? (int) ceil((float) $seconds) : null];
    }

    private function gemini(string $bytes, string $mime): array
    {
        try {
            $response = Http::withHeaders(['x-goog-api-key' => app(WebSearch::class)->key()])->acceptJson()->asJson()
                ->connectTimeout(10)->timeout(300)->withOptions(['allow_redirects' => false])
                ->post(config('chatflex.live.base_url').'/v1beta/models/'.config('chatflex.search.model').':generateContent', [
                    'contents' => [['role' => 'user', 'parts' => [
                        ['text' => 'اكتب كل الكلام اللي في التسجيل هذا (محاضرة) كنص كامل بنفس لغته، بدون ملخص ولا تعليق.'],
                        ['inline_data' => ['mime_type' => $mime, 'data' => base64_encode($bytes)]],
                    ]]],
                ]);
        } catch (Throwable) {
            throw new RuntimeException('lecture_unreadable');
        }
        $text = trim(implode("\n", array_filter(array_map(
            fn ($part) => is_array($part) && is_string($part['text'] ?? null) ? $part['text'] : null,
            (array) $response->json('candidates.0.content.parts', [])
        ))));
        if (! $response->successful() || $text === '') {
            throw new RuntimeException('lecture_unreadable');
        }

        return ['text' => $text, 'seconds' => null];
    }

    private function openAiKey(): string
    {
        return trim((string) config('chatflex.openai.api_key', ''));
    }
}
