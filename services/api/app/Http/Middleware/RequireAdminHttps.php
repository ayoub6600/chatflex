<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;

class RequireAdminHttps
{
    public function handle(Request $request, Closure $next)
    {
        abort_unless(app()->environment(['local', 'testing']) || $request->isSecure(), 426, 'HTTPS required.');

        return $next($request);
    }
}
