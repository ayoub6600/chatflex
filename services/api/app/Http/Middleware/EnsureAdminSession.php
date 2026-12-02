<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;

class EnsureAdminSession
{
    public function handle(Request $request, Closure $next)
    {
        $user = Auth::guard('web')->user();
        abort_unless($user, 401);
        abort_unless($user->is_admin, 403);

        return $next($request);
    }
}
