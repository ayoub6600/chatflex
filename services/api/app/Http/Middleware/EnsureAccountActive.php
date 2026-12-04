<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;

/** Blocks API access for accounts the owner suspended from the console. */
class EnsureAccountActive
{
    public function handle(Request $request, Closure $next)
    {
        if ($request->user()?->suspended_at !== null) {
            return response()->json(['code' => 'account_suspended', 'message' => 'تم إيقاف هذا الحساب. تواصل مع الدعم.'], 403);
        }

        return $next($request);
    }
}
