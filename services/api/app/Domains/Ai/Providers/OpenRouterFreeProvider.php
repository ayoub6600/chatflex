<?php

namespace App\Domains\Ai\Providers;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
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
        // The free router hands each call to whichever free model is up, and about half of them
        // fail fast: try a few times (another model each time) before giving up.
        $attempts = max(1, (int) config('chatflex.openrouter_free.attempts', 3));
        $started = microtime(true);
        for ($attempt = 1; ; $attempt++) {
            $response = null;
            try {
                $response = Http::withToken($key)->acceptJson()->connectTimeout(5)->timeout(45)
                    ->post('https://openrouter.ai/api/v1/chat/completions', [
                        'model' => $model,
                        'messages' => $messages,
                        'max_tokens' => max(1, min(2048, $this->configuredOutputTokens ?? (int) config('chatflex.openrouter_free.max_output_tokens', 512))),
                        'provider' => ['max_price' => ['prompt' => 0, 'completion' => 0, 'request' => 0]],
                    ]);
                $content = $response->json('choices.0.message.content');
            } catch (ConnectionException) {
                $content = null;
            }
            if ($response !== null && $response->successful() && is_string($content) && trim($content) !== '') {
                break;
            }
            Log::warning('OpenRouter free reply failed', [
                'attempt' => $attempt, 'status' => $response?->status(),
                'model' => $response?->json('model'), 'error' => mb_substr((string) ($response?->json('error.message') ?? ''), 0, 200),
            ]);
            // Stop when out of tries, or when another try could keep the person waiting too long.
            if ($attempt >= $attempts || microtime(true) - $started > 40) {
                throw new RuntimeException('Free provider could not complete the request.');
            }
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
