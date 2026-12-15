<?php

namespace App\Domains\Ai\Vision;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Providers\FailoverProvider;
use App\Domains\Ai\Providers\GeminiVisionProvider;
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

    /**
     * A chat photo: the seeing model only describes it, and the customer's own model answers
     * (in Libyan, like every reply). A chosen model that sees for itself answers directly.
     */
    public function forChat(AiProvider $chosen, bool $premium = false): ?AiProvider
    {
        $eyes = $this->for($chosen, premium: $premium);
        if ($eyes === null || $eyes === $chosen || in_array($chosen->id(), self::SEEING, true)) {
            return $eyes;
        }

        return new SeeThenAnswer($eyes, $chosen);
    }

    public function for(AiProvider $chosen, ?int $outputTokens = null, bool $premium = false): ?AiProvider
    {
        // The local mock (tests, demos) answers photos itself.
        if ($chosen->id() === 'mock') {
            return $chosen;
        }
        $chain = [];
        // The owner (and paid plans when Gemini billing is on) get Gemini first: clean Arabic, sharp eyes.
        $gemini = config('chatflex.speech.gemini.key');
        if ($premium && is_string($gemini) && $gemini !== '') {
            $chain[] = new GeminiVisionProvider;
        }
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

        // First in line answers; when it is busy or can't read the picture, the next one sees it instead.
        return count($chain) === 1 ? $chain[0] : new FailoverProvider($chain[0], array_slice($chain, 1));
    }
}
