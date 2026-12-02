<?php

namespace App\Providers;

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
        $this->app->bind(AiProvider::class, fn () => match (config('chatflex.ai_provider')) {
            'mock' => new MockAiProvider,
            'openai' => new OpenAiProvider,
            'openrouter_free' => new OpenRouterFreeProvider,
            default => throw new \RuntimeException('Unknown AI provider.'),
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
