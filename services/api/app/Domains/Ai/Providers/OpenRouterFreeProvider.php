<?php

namespace App\Domains\Ai\Providers;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use Illuminate\Support\Facades\Http;
use RuntimeException;

final class OpenRouterFreeProvider implements AiProvider
{
    public function __construct(private readonly ?string $configuredModel = null, private readonly ?int $configuredOutputTokens = null) {}

    public function id(): string
    {
        return 'openrouter_free';
    }

    public function models(): array
    {
        return [[
            'id' => $this->model(),
            'name' => 'OpenRouter Free',
            'provider' => $this->id(),
            'description' => 'تجربة نصية بنموذج مجاني؛ التوفر والحدود يتغيران.',
            'capabilities' => ['text'],
            'relative_cost' => 'free',
        ]];
    }

    public function respond(AiRequest $request): AiResult
    {
        $key = config('chatflex.openrouter_free.api_key');
        $model = $this->model();
        if (! is_string($key) || $key === '') {
            throw new RuntimeException('OpenRouter is not configured.');
        }
        $messages = array_map(fn ($message) => [
            'role' => $message['role'], 'content' => $message['content'],
        ], $request->context['messages'] ?? []);
        $image = $request->context['image'] ?? null;
        $messages[] = ['role' => 'user', 'content' => is_array($image) ? [
            ['type' => 'text', 'text' => $request->message],
            ['type' => 'image_url', 'image_url' => ['url' => 'data:'.$image['mime'].';base64,'.$image['base64']]],
        ] : $request->message];
        if (is_string($request->context['system'] ?? null) && $request->context['system'] !== '') {
            array_unshift($messages, ['role' => 'system', 'content' => $request->context['system']]);
        }
        $response = Http::withToken($key)->acceptJson()->timeout(45)
            ->post('https://openrouter.ai/api/v1/chat/completions', [
                'model' => $model,
                'messages' => $messages,
                'max_tokens' => max(1, min(2048, $this->configuredOutputTokens ?? (int) config('chatflex.openrouter_free.max_output_tokens', 512))),
                'provider' => ['max_price' => ['prompt' => 0, 'completion' => 0, 'request' => 0]],
            ]);
        $content = $response->json('choices.0.message.content');
        if (! $response->successful() || ! is_string($content) || trim($content) === '') {
            throw new RuntimeException('Free provider could not complete the request.');
        }

        return new AiResult(text: $content, model: $model, usage: [
            'input_tokens' => $response->json('usage.prompt_tokens'),
            'output_tokens' => $response->json('usage.completion_tokens'),
        ]);
    }

    private function model(): string
    {
        $model = $this->configuredModel ?? config('chatflex.openrouter_free.model');
        if (! is_string($model) || ($model !== 'openrouter/free' && ! str_ends_with($model, ':free'))) {
            throw new RuntimeException('Only explicitly free OpenRouter models are allowed.');
        }

        return $model;
    }
}
