<?php

namespace App\Domains\Ai\Vision;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Providers\OpenAiProvider;
use App\Domains\Ai\Providers\OpenRouterFreeProvider;

/**
 * Photos need a model that can see. DeepSeek and Bedrock text models can't, so a
 * message with a photo goes to the free OpenRouter vision route first, then OpenAI,
 * whichever has a key. Returns null when no seeing model is configured.
 */
final class VisionRouter
{
    public const SEEING = ['mock', 'openrouter_free', 'openai'];

    public function for(AiProvider $chosen, ?int $outputTokens = null): ?AiProvider
    {
        if (in_array($chosen->id(), self::SEEING, true)) {
            return $chosen;
        }
        $openRouter = config('chatflex.openrouter_free.api_key');
        if (is_string($openRouter) && $openRouter !== '') {
            return new OpenRouterFreeProvider((string) config('chatflex.openrouter_free.vision_model', 'openrouter/free'), $outputTokens);
        }
        $openAi = config('chatflex.openai.api_key');
        if (is_string($openAi) && $openAi !== '' && is_string(config('chatflex.openai.model'))) {
            return new OpenAiProvider;
        }

        return null;
    }
}
