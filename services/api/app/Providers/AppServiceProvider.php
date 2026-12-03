<?php

namespace App\Providers;

use App\Domains\Ai\AiRuntime;
use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\ProviderFactory;
use Illuminate\Support\ServiceProvider;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        $this->app->bind(AiProvider::class, fn () => app(ProviderFactory::class)->make(app(AiRuntime::class)->snapshot()));
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        //
    }
}
