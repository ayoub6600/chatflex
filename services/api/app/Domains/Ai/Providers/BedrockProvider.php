<?php

namespace App\Domains\Ai\Providers;

use App\Domains\Ai\Usage\SpendMeter;
use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * Amazon models (Nova, Ergo) through Amazon Bedrock's Converse API, billed per use.
 * Authenticates with a Bedrock API key (bearer token) that stays on the server.
 */
final class BedrockProvider implements AiProvider
{
    /** Only Amazon's own models, optionally through a cross-region inference profile. */
    public const MODEL_PATTERN = '/^((us|eu|apac|global)\.)?amazon\.(nova|ergo)[a-z0-9.\-]*(:\d+)?$/';

    public function __construct(private readonly ?int $configuredOutputTokens = null) {}

    public function id(): string
    {
        return 'bedrock';
    }

    public function models(): array
    {
        return [[
            'id' => $this->model(),
            'name' => 'ChatFlex',
            'provider' => $this->id(),
            'description' => 'نموذج نصي مدفوع من أمازون موصول عبر الخادم.',
            'capabilities' => ['text'],
            'relative_cost' => 'metered',
        ]];
    }

    public function respond(AiRequest $request): AiResult
    {
        $key = config('chatflex.bedrock.api_key');
        if (! is_string($key) || trim($key) === '') {
            throw new RuntimeException('Amazon Bedrock is not configured.');
        }
        $region = (string) config('chatflex.bedrock.region', 'us-east-1');
        if (preg_match('/^[a-z]{2}(-[a-z]+)+-\d$/', $region) !== 1) {
            throw new RuntimeException('Invalid Bedrock region.');
        }
        $model = $this->model();
        $messages = [];
        foreach ([...($request->context['messages'] ?? []), ['role' => 'user', 'content' => $request->message]] as $message) {
            $role = $message['role'] === 'assistant' ? 'assistant' : 'user';
            $text = (string) $message['content'];
            if (trim($text) === '') {
                continue;
            }
            // Converse needs turns to alternate, so consecutive turns from the same side are joined.
            $last = array_key_last($messages);
            if ($last !== null && $messages[$last]['role'] === $role) {
                $messages[$last]['content'][0]['text'] .= "\n\n".$text;
            } else {
                $messages[] = ['role' => $role, 'content' => [['text' => $text]]];
            }
        }
        if (($messages[0]['role'] ?? 'user') !== 'user') {
            array_shift($messages);
        }
        $body = [
            'messages' => $messages,
            'inferenceConfig' => ['maxTokens' => max(1, min(2048, $this->configuredOutputTokens ?? 512))],
        ];
        if (is_string($request->context['system'] ?? null) && $request->context['system'] !== '') {
            $body['system'] = [['text' => $request->context['system'].($request->context['system_tail'] ?? '')]];
        }
        $url = "https://bedrock-runtime.{$region}.amazonaws.com/model/".rawurlencode($model).'/converse';
        $response = Http::withToken($key)->acceptJson()->timeout(45)->post($url, $body);
        $text = collect($response->json('output.message.content') ?? [])->pluck('text')->filter(fn ($part) => is_string($part))->implode('');
        if (! $response->successful() || trim($text) === '') {
            throw new RuntimeException('Amazon Bedrock could not complete the request.');
        }

        SpendMeter::text('bedrock', $model, $response->json('usage.inputTokens'), $response->json('usage.outputTokens'));

        return new AiResult(text: $text, model: $model, usage: [
            'input_tokens' => $response->json('usage.inputTokens'),
            'output_tokens' => $response->json('usage.outputTokens'),
        ]);
    }

    private function model(): string
    {
        $model = (string) config('chatflex.bedrock.model', 'global.amazon.nova-2-lite-v1:0');
        if (preg_match(self::MODEL_PATTERN, $model) !== 1) {
            throw new RuntimeException('Unsupported Bedrock model.');
        }

        return $model;
    }
}
