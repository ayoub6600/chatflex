<?php

namespace App\Providers;

use App\Domains\Ai\AiRuntime;
use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Providers\MockAiProvider;
use App\Domains\Ai\Providers\OpenAiProvider;
use App\Domains\Ai\Providers\OpenRouterFreeProvider;
use Illuminate\Support\ServiceProvider;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        $this->app->bind(AiProvider::class, function () {
            $profile = app(AiRuntime::class)->snapshot();

            return match ($profile['provider']) {
                'mock' => new MockAiProvider,
                'openai' => new OpenAiProvider,
                'openrouter_free' => new OpenRouterFreeProvider($profile['free_model'], $profile['max_output_tokens']),
                default => throw new \RuntimeException('Unknown AI provider.'),
            };
        });
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        //
    }
}
