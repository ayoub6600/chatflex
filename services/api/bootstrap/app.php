<?php

use App\Domains\Monitoring\AppErrors;
use App\Http\Middleware\ThrottlePerRoute;
use Illuminate\Foundation\Application;
use Illuminate\Foundation\Configuration\Exceptions;
use Illuminate\Foundation\Configuration\Middleware;
use Illuminate\Http\Request;

return Application::configure(basePath: dirname(__DIR__))
    ->withRouting(
        web: __DIR__.'/../routes/web.php',
        api: __DIR__.'/../routes/api.php',
        commands: __DIR__.'/../routes/console.php',
        health: '/up',
    )
    ->withMiddleware(function (Middleware $middleware): void {
        $middleware->alias(['throttle' => ThrottlePerRoute::class]);
        $middleware->redirectGuestsTo(fn (Request $request): ?string => $request->is('api/*', 'admin/*') || $request->expectsJson() ? null : '/');
    })
    ->withExceptions(function (Exceptions $exceptions): void {
        // Light error tracking: every unexpected server error lands in the owner console («الأخطاء»).
        $exceptions->report(fn (Throwable $e) => AppErrors::exception($e));
        $exceptions->shouldRenderJsonWhen(
            fn (Request $request) => $request->is('api/*') || $request->expectsJson(),
        );
    })->create();
