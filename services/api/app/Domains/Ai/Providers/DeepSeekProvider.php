<?php

namespace App\Domains\Ai\Providers;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * DeepSeek through its OpenAI-compatible chat completions API. The key stays on the server.
 */
final class DeepSeekProvider implements AiProvider
{
    public const ENDPOINT = 'https://api.deepseek.com/chat/completions';

    /** Models this app allows; anything else is a configuration mistake. */
    public const MODELS = ['deepseek-flash', 'deepseek-v4-pro'];

    public function __construct(private readonly ?int $configuredOutputTokens = null) {}

    public function id(): string
    {
        return 'deepseek';
    }

    public function models(): array
    {
        return [[
            'id' => $this->model(),
            'name' => 'ChatFlex',
            'provider' => $this->id(),
            'description' => 'نموذج نصي مدفوع موصول عبر الخادم.',
            'capabilities' => ['text'],
            'relative_cost' => 'metered',
        ]];
    }

    public function respond(AiRequest $request): AiResult
    {
        $key = config('chatflex.deepseek.api_key');
        if (! is_string($key) || trim($key) === '') {
            throw new RuntimeException('DeepSeek is not configured.');
        }
        // «ذكي» in the app: the stronger model, thinking first, room for a fuller answer.
        $smart = ($request->context['level'] ?? null) === 'smart';
        $model = $smart ? 'deepseek-v4-pro' : $this->model();
        $messages = array_map(fn ($message) => [
            'role' => $message['role'], 'content' => $message['content'],
        ], $request->context['messages'] ?? []);
        $messages[] = ['role' => 'user', 'content' => $request->message];
        if (is_string($request->context['system'] ?? null) && $request->context['system'] !== '') {
            array_unshift($messages, ['role' => 'system', 'content' => $request->context['system']]);
        }
        $response = Http::withToken($key)->acceptJson()->timeout($smart ? 90 : 45)->post(self::ENDPOINT, [
            'model' => $model,
            'messages' => $messages,
            'max_tokens' => $smart ? 4096 : max(1, min(2048, $this->configuredOutputTokens ?? 512)),
            'thinking' => ['type' => $smart ? 'enabled' : 'disabled'],
            'stream' => false,
        ]);
        $content = $response->json('choices.0.message.content');
        if (! $response->successful() || ! is_string($content) || trim($content) === '') {
            throw new RuntimeException('DeepSeek could not complete the request.');
        }

        return new AiResult(text: $content, model: $model, usage: [
            'input_tokens' => $response->json('usage.prompt_tokens'),
            'output_tokens' => $response->json('usage.completion_tokens'),
        ]);
    }

    private function model(): string
    {
        $model = config('chatflex.deepseek.model', 'deepseek-flash');
        if (! in_array($model, self::MODELS, true)) {
            throw new RuntimeException('Unsupported DeepSeek model.');
        }

        return $model;
    }
}
