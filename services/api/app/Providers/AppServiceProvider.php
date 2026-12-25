<?php

namespace App\Providers;

use App\Domains\Ai\AiRuntime;
use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\ProviderFactory;
use App\Domains\Ai\Streaming\ReplyStream;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\ServiceProvider;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        $this->app->scoped(ReplyStream::class);
        $this->app->bind(AiProvider::class, fn () => app(ProviderFactory::class)->make(app(AiRuntime::class)->snapshot()));
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        // Libyan mobile networks put many customers behind one address, so the strict limit is per
        // email and address together; the address alone gets room for a busy launch day.
        RateLimiter::for('sign-in', function (Request $request) {
            $path = $request->path();
            $email = $request->input('email');
            $limits = [Limit::perMinute((int) config('chatflex.limits.sign_in_per_ip', 60))->by($path.'|'.$request->ip())];
            if (is_string($email) && $email !== '') {
                $limits[] = Limit::perMinute(5)->by($path.'|'.$request->ip().'|'.mb_strtolower(trim($email)));
                // Guessing one account's password from many addresses.
                $limits[] = Limit::perMinute(20)->by($path.'|'.mb_strtolower(trim($email)));
            }

            return $limits;
        });
        RateLimiter::for('guest-chat', fn (Request $request) => Limit::perHour((int) config('chatflex.guest.hourly_per_ip', 120))->by('guest-chat|'.$request->ip()));
    }
}
