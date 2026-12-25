<?php

namespace App\Domains\Ai\Providers;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use App\Domains\Ai\Streaming\OpenAiChat;
use App\Domains\Monitoring\DeepSeekBudget;
use RuntimeException;

/**
 * DeepSeek through its OpenAI-compatible chat completions API. The key stays on the server.
 */
final class DeepSeekProvider implements AiProvider
{
    public const ENDPOINT = 'https://api.deepseek.com/chat/completions';

    /** Models this app allows; anything else is a configuration mistake. */
    public const MODELS = ['deepseek-flash', 'deepseek-v4-pro'];

    /** A full answer is never cut short: the console's lower setting was trimming real work mid-sentence. */
    private const MIN_OUTPUT_TOKENS = 1536;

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
        // Visitors and free accounts stop at the daily ceiling; the next provider (free models) answers.
        if (($request->context['unpaid'] ?? false) === true && ! DeepSeekBudget::openToUnpaid()) {
            throw new RuntimeException('DeepSeek daily ceiling reached.');
        }
        // «ذكي» in the app: the stronger model, thinking first, room for a fuller answer.
        $smart = ($request->context['level'] ?? null) === 'smart';
        // «تفكير عميق» turned on by the customer: think long, with the most room and time.
        $deep = (bool) ($request->context['deep'] ?? false);
        // «تلقائي» with a hard ask (maths, a plan, code, several asks): think first. The owner and
        // subscribers get the stronger model for it; everyone else thinks on the cheap one.
        $thinks = $smart || $deep || (bool) ($request->context['think'] ?? false);
        $model = $smart || ($thinks && (bool) ($request->context['strong'] ?? false)) ? 'deepseek-v4-pro' : $this->model();
        // A file made from the chat (FileMaker) is long: more room and more time.
        $file = isset($request->context['file']);
        $messages = array_map(fn ($message) => [
            'role' => $message['role'], 'content' => $message['content'],
        ], $request->context['messages'] ?? []);
        $messages[] = ['role' => 'user', 'content' => $request->message];
        if (is_string($request->context['system'] ?? null) && $request->context['system'] !== '') {
            array_unshift($messages, ['role' => 'system', 'content' => $request->context['system']]);
        }
        // Per-message notes go right before the question, after the cacheable fixed prefix.
        if (is_string($request->context['system_tail'] ?? null) && trim($request->context['system_tail']) !== '') {
            array_splice($messages, count($messages) - 1, 0, [['role' => 'system', 'content' => $request->context['system_tail']]]);
        }
        $reply = OpenAiChat::call(self::ENDPOINT, $key, [
            'model' => $model,
            'messages' => $messages,
            // Thinking tokens count toward the cap, so a thinking reply gets much more room.
            'max_tokens' => $thinks ? ($file || $deep ? 12288 : 8192) : ($file ? 8192 : max(self::MIN_OUTPUT_TOKENS, min(2048, $this->configuredOutputTokens ?? 512))),
            'thinking' => ['type' => $thinks ? 'enabled' : 'disabled'],
        ], $file || $deep ? 170 : ($thinks ? 120 : 45));

        DeepSeekBudget::record($model, $reply['input'], $reply['output']);

        return new AiResult(text: $reply['text'], model: $model, usage: [
            'input_tokens' => $reply['input'],
            'output_tokens' => $reply['output'],
        ], thinking: $reply['thinking'] ?? null);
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
