<?php

namespace App\Domains\Ai;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Providers\DeepSeekProvider;
use App\Domains\Ai\Providers\FailoverProvider;
use App\Domains\Ai\Providers\MockAiProvider;
use App\Domains\Ai\Providers\OpenAiProvider;
use App\Domains\Ai\Providers\OpenRouterFreeProvider;
use RuntimeException;

/** Builds the active AI provider from the runtime profile, wrapped with configured fallbacks. */
final class ProviderFactory
{
    /** @param array<string, mixed> $profile */
    public function make(array $profile): AiProvider
    {
        $primary = $this->single((string) $profile['provider'], $profile);
        if ($primary->id() === 'mock') {
            return $primary;
        }
        $fallbacks = [];
        foreach ($this->fallbackIds() as $id) {
            // Never fall back to fake replies, and never to the provider that already failed.
            if ($id !== 'mock' && $id !== $primary->id()) {
                $fallbacks[] = $this->single($id, $profile);
            }
        }

        return $fallbacks === [] ? $primary : new FailoverProvider($primary, $fallbacks);
    }

    /** @param array<string, mixed> $profile */
    public function single(string $id, array $profile): AiProvider
    {
        return match ($id) {
            'mock' => new MockAiProvider,
            'openai' => new OpenAiProvider,
            'deepseek' => new DeepSeekProvider($profile['max_output_tokens']),
            'openrouter_free' => new OpenRouterFreeProvider($profile['free_model'], $profile['max_output_tokens']),
            default => throw new RuntimeException('Unknown AI provider.'),
        };
    }

    /** @return list<string> */
    private function fallbackIds(): array
    {
        $ids = array_map('trim', explode(',', (string) config('chatflex.ai_fallbacks', '')));

        return array_values(array_unique(array_filter($ids, fn ($id) => $id !== '')));
    }
}
