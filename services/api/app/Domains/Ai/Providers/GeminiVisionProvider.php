<?php

namespace App\Domains\Ai\Providers;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * Photos for the owner (and paid plans once the Gemini key has billing): Gemini Flash reads
 * pictures well and writes clean Arabic, unlike the free router's models.
 */
final class GeminiVisionProvider implements AiProvider
{
    public function id(): string
    {
        return 'gemini_vision';
    }

    public function models(): array
    {
        return [[
            'id' => $this->model(), 'name' => 'Gemini Flash', 'provider' => $this->id(),
            'description' => 'يشوف الصور ويرد بعربي صحيح.', 'capabilities' => ['text', 'image'], 'relative_cost' => 'low',
        ]];
    }

    public function respond(AiRequest $request): AiResult
    {
        $key = config('chatflex.speech.gemini.key');
        if (! is_string($key) || $key === '') {
            throw new RuntimeException('Gemini is not configured.');
        }
        $contents = [];
        foreach ($request->context['messages'] ?? [] as $message) {
            if (is_string($message['content'] ?? null) && trim($message['content']) !== '') {
                $contents[] = ['role' => $message['role'] === 'assistant' ? 'model' : 'user', 'parts' => [['text' => $message['content']]]];
            }
        }
        $image = $request->context['image'] ?? null;
        $images = is_array($request->context['images'] ?? null) ? $request->context['images'] : (is_array($image) ? [$image] : []);
        $parts = [['text' => $request->message]];
        foreach ($images as $picture) {
            $parts[] = ['inline_data' => ['mime_type' => $picture['mime'], 'data' => $picture['base64']]];
        }
        $contents[] = ['role' => 'user', 'parts' => $parts];
        $system = trim(implode("\n", array_filter([
            is_string($request->context['system'] ?? null) ? $request->context['system'] : null,
            is_string($request->context['system_tail'] ?? null) ? $request->context['system_tail'] : null,
        ])));
        $payload = ['contents' => $contents, 'generationConfig' => ['maxOutputTokens' => 2048]];
        if ($system !== '') {
            $payload['systemInstruction'] = ['parts' => [['text' => $system]]];
        }
        // Busy Gemini (503 «high demand») or a slow one hands over to the free eyes within seconds.
        $response = Http::withHeaders(['x-goog-api-key' => $key])->acceptJson()->asJson()
            ->connectTimeout(4)->timeout((int) config('chatflex.vision.gemini_timeout_seconds', 15))->withOptions(['allow_redirects' => false])
            ->post(config('chatflex.live.base_url').'/v1beta/models/'.$this->model().':generateContent', $payload);
        $text = trim(implode('', array_filter(array_map(
            fn ($part) => is_array($part) && is_string($part['text'] ?? null) && ! ($part['thought'] ?? false) ? $part['text'] : null,
            (array) $response->json('candidates.0.content.parts', [])
        ))));
        if (! $response->successful() || $text === '') {
            throw new RuntimeException('Gemini vision failed with status '.$response->status().'.');
        }

        return new AiResult(text: $text, model: $this->model(), usage: [
            'input_tokens' => $response->json('usageMetadata.promptTokenCount'),
            'output_tokens' => $response->json('usageMetadata.candidatesTokenCount'),
        ]);
    }

    private function model(): string
    {
        return (string) config('chatflex.vision.gemini_model', 'gemini-3.8-flash');
    }
}
