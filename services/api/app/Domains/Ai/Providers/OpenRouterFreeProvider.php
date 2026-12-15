<?php

namespace App\Domains\Ai\Providers;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use App\Domains\Ai\Streaming\OpenAiChat;
use App\Domains\Ai\Usage\SpendMeter;
use App\Domains\Ai\Streaming\ReplyStream;
use Illuminate\Http\Client\ConnectionException;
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
        // One photo from the chat, or several pages at once (study notes).
        $images = is_array($request->context['images'] ?? null) ? $request->context['images'] : (is_array($image) ? [$image] : []);
        $messages[] = ['role' => 'user', 'content' => $images !== [] ? [
            ['type' => 'text', 'text' => $request->message],
            ...array_map(fn (array $picture) => ['type' => 'image_url', 'image_url' => ['url' => 'data:'.$picture['mime'].';base64,'.$picture['base64']]], $images),
        ] : $request->message];
        if (is_string($request->context['system'] ?? null) && $request->context['system'] !== '') {
            array_unshift($messages, ['role' => 'system', 'content' => $request->context['system']]);
        }
        // Per-message notes go right before the question, after the cacheable fixed prefix.
        if (is_string($request->context['system_tail'] ?? null) && trim($request->context['system_tail']) !== '') {
            array_splice($messages, count($messages) - 1, 0, [['role' => 'system', 'content' => $request->context['system_tail']]]);
        }
        // The free router hands each call to whichever free model is up, and about half of them
        // fail fast: try a few times (another model each time) before giving up.
        $attempts = max(1, (int) config('chatflex.openrouter_free.attempts', 3));
        // While the app listens live, a free model that has not started writing within a few
        // seconds hands over to the next provider, so the customer never sits waiting.
        $streaming = app(ReplyStream::class)->active() && app(ReplyStream::class)->fallbackReady;
        $firstToken = $streaming ? max(1.0, (float) config('chatflex.openrouter_free.first_token_seconds', 5)) : null;
        $budget = $streaming ? max(2.0, (float) config('chatflex.openrouter_free.budget_seconds', 9)) : 40.0;
        $started = microtime(true);
        for ($attempt = 1; ; $attempt++) {
            try {
                $reply = OpenAiChat::call('https://openrouter.ai/api/v1/chat/completions', $key, [
                    'model' => $model,
                    'messages' => $messages,
                    'max_tokens' => max(1, min(isset($request->context['file']) ? 8192 : 2048, $this->configuredOutputTokens ?? (int) config('chatflex.openrouter_free.max_output_tokens', 512))),
                    'provider' => ['max_price' => ['prompt' => 0, 'completion' => 0, 'request' => 0]],
                ], isset($request->context['file']) ? 120 : 45, $firstToken === null ? null : max(1.0, min($firstToken, $budget - (microtime(true) - $started))));
                break;
            } catch (ConnectionException|RuntimeException $exception) {
                app(ReplyStream::class)->reset();
                Log::warning('OpenRouter free reply failed', ['attempt' => $attempt, 'error' => mb_substr($exception->getMessage(), 0, 200)]);
            }
            // Stop when out of tries, or when another try could keep the person waiting too long.
            if ($attempt >= $attempts || microtime(true) - $started > $budget - 1.0) {
                throw new RuntimeException('Free provider could not complete the request.');
            }
        }

        SpendMeter::text('openrouter_free', $model, $reply['input'], $reply['output']);

        return new AiResult(text: $reply['text'], model: $model, usage: [
            'input_tokens' => $reply['input'],
            'output_tokens' => $reply['output'],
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
