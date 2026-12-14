<?php

namespace App\Domains\Ai\Vision;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Providers\FailoverProvider;
use App\Domains\Ai\Providers\OpenAiProvider;
use App\Domains\Ai\Providers\OpenRouterFreeProvider;

/**
 * Photos need a model that can see. DeepSeek and Bedrock text models can't, so a
 * message with a photo goes to the free OpenRouter vision route first, then OpenAI
 * when the free route fails (each only if it has a key). Returns null when no seeing model is configured.
 */
final class VisionRouter
{
    public const SEEING = ['mock', 'openrouter_free', 'openai'];

    public function for(AiProvider $chosen, ?int $outputTokens = null): ?AiProvider
    {
        // The local mock (tests, demos) answers photos itself.
        if ($chosen->id() === 'mock') {
            return $chosen;
        }
        $chain = [];
        $openRouter = config('chatflex.openrouter_free.api_key');
        if (is_string($openRouter) && $openRouter !== '') {
            $chain[] = new OpenRouterFreeProvider((string) config('chatflex.openrouter_free.vision_model', 'openrouter/free'), $outputTokens);
        }
        $openAi = config('chatflex.openai.api_key');
        if (is_string($openAi) && $openAi !== '' && is_string(config('chatflex.openai.model'))) {
            $chain[] = new OpenAiProvider;
        }
        if ($chain === []) {
            return in_array($chosen->id(), self::SEEING, true) ? $chosen : null;
        }

        // Free vision first; when it is busy or can't read the picture, OpenAI sees it instead.
        return count($chain) === 1 ? $chain[0] : new FailoverProvider($chain[0], array_slice($chain, 1));
    }
}
