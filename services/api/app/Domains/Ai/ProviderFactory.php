<?php

namespace App\Domains\Ai;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Providers\BedrockProvider;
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
            'bedrock' => new BedrockProvider($profile['max_output_tokens']),
            'openrouter_free' => new OpenRouterFreeProvider($profile['free_model'], $profile['max_output_tokens']),
            default => throw new RuntimeException('Unknown AI provider.'),
        };
    }

    /**
     * Picks who answers a customer's message. Free customers get the free models only (zero cost);
     * a paid tier gets its own provider first, then the usual fallbacks, ending with the free models.
     * A tier whose provider has no server key yet is answered like the platform default.
     *
     * @param  array<string, mixed>  $profile
     */
    public function forCustomer(AiProvider $default, array $profile, ?object $plan): AiProvider
    {
        if ($default->id() === 'mock') {
            return $default;
        }
        if ($plan === null) {
            $freeOnly = (bool) config('chatflex.free_tier_free_models_only', true);

            if (! $freeOnly || ! $this->configured('openrouter_free')) {
                return $default;
            }
            $free = $default->id() === 'openrouter_free' ? $default : $this->single('openrouter_free', $profile);
            // The free models sometimes fail or time out: then cheap DeepSeek answers, so nobody is left without a reply.
            $rescue = (string) config('chatflex.free_tier_rescue', 'deepseek');

            return $rescue !== '' && $rescue !== 'openrouter_free' && $rescue !== 'mock' && $this->configured($rescue)
                ? new FailoverProvider($free, [$this->single($rescue, $profile)]) : $free;
        }
        $tier = is_string($plan->provider ?? null) ? $plan->provider : '';
        if ($tier === '' || $tier === 'mock' || $tier === $default->id() || ! $this->configured($tier)) {
            return $default;
        }
        $fallbacks = [];
        foreach (array_unique([...$this->fallbackIds(), (string) $profile['provider'], 'openrouter_free']) as $id) {
            if ($id !== 'mock' && $id !== $tier && $this->configured($id)) {
                $fallbacks[] = $this->single($id, $profile);
            }
        }

        return new FailoverProvider($this->single($tier, $profile), $fallbacks);
    }

    /** Whether the server has a key for a live provider. */
    public function configured(string $id): bool
    {
        $key = match ($id) {
            'openrouter_free', 'deepseek', 'openai', 'bedrock' => config("chatflex.{$id}.api_key"),
            default => null,
        };

        return is_string($key) && trim($key) !== '';
    }

    /** @return list<string> */
    private function fallbackIds(): array
    {
        $ids = array_map('trim', explode(',', (string) config('chatflex.ai_fallbacks', '')));
        $ids = array_values(array_unique(array_filter($ids, fn ($id) => $id !== '')));
        if ($ids !== []) {
            return $ids;
        }

        // Nothing set: the cheap providers we have keys for, so one failing
        // provider never leaves the person without a reply.
        return array_values(array_filter(['deepseek', 'openrouter_free'], fn ($id) => $this->configured($id)));
    }
}
