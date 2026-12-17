<?php

namespace App\Domains\Ai\Providers;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use Illuminate\Support\Facades\Http;
use RuntimeException;

final class OpenAiProvider implements AiProvider
{
    public function id(): string
    {
        return 'openai';
    }

    public function models(): array
    {
        $model = config('chatflex.openai.model');

        return is_string($model) && $model !== '' ? [[
            'id' => $model, 'name' => 'ChatFlex', 'provider' => 'openai',
            'description' => 'نموذج نصي موصول عبر الخادم.',
            'capabilities' => ['text'], 'relative_cost' => 'metered',
        ]] : [];
    }

    public function respond(AiRequest $request): AiResult
    {
        $key = config('chatflex.openai.api_key');
        $model = config('chatflex.openai.model');
        if (! is_string($key) || $key === '' || ! is_string($model) || $model === '') {
            throw new RuntimeException('OpenAI provider is not configured.');
        }

        $history = $request->context['messages'] ?? [];
        $input = array_map(fn ($message) => [
            'role' => $message['role'], 'content' => $message['content'],
        ], $history);
        $image = $request->context['image'] ?? null;
        $images = is_array($request->context['images'] ?? null) ? $request->context['images'] : (is_array($image) ? [$image] : []);
        $input[] = ['role' => 'user', 'content' => $images !== [] ? [
            ['type' => 'input_text', 'text' => $request->message],
            ...array_map(fn (array $picture) => ['type' => 'input_image', 'image_url' => 'data:'.$picture['mime'].';base64,'.$picture['base64']], $images),
        ] : $request->message];
        $payload = [
            'model' => $model,
            'input' => $input,
            'store' => false,
            'max_output_tokens' => max(1, min(2048, (int) config('chatflex.openai.max_output_tokens', 512))),
        ];
        if (is_string($request->context['system'] ?? null) && $request->context['system'] !== '') {
            $payload['instructions'] = $request->context['system'].($request->context['system_tail'] ?? '');
        }
        $response = Http::withToken($key)->acceptJson()->timeout(45)
            ->post('https://api.openai.com/v1/responses', $payload);
        if (! $response->successful() || $response->json('status') !== 'completed') {
            throw new RuntimeException('AI provider could not complete the request.');
        }
        $text = '';
        foreach ($response->json('output', []) as $item) {
            if (($item['type'] ?? null) !== 'message') {
                continue;
            }
            foreach ($item['content'] ?? [] as $part) {
                if (($part['type'] ?? null) === 'output_text' && is_string($part['text'] ?? null)) {
                    $text .= $part['text'];
                }
            }
        }
        if ($text === '') {
            throw new RuntimeException('AI provider returned no text.');
        }

        return new AiResult(text: $text, model: $model, usage: [
            'input_tokens' => $response->json('usage.input_tokens'),
            'output_tokens' => $response->json('usage.output_tokens'),
        ]);
    }
}
