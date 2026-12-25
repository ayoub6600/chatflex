<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Illuminate\Routing\Middleware\ThrottleRequests;

/**
 * «throttle:5,1» counts this route only. Laravel keeps one counter per person for every route
 * without a prefix, so opening the app or chatting as a visitor used up the 5 tries of the
 * sign-up button (429), and one long decay (30 an hour) locked the short ones for an hour.
 */
class ThrottlePerRoute extends ThrottleRequests
{
    /**
     * @param  Request  $request
     * @param  int|string  $maxAttempts
     * @param  float|int  $decayMinutes
     * @param  string  $prefix
     */
    public function handle($request, Closure $next, $maxAttempts = 60, $decayMinutes = 1, $prefix = '')
    {
        $route = $request->route();
        if (! is_numeric($maxAttempts) || $route === null) {
            // A named limiter («throttle:sign-in») makes its own keys.
            return parent::handle(...func_get_args());
        }
        if ($prefix === '') {
            // The limit is part of the key: a group's limit and its route's own limit count apart.
            $prefix = implode('|', [$request->method(), $route->getDomain(), $route->uri(), $maxAttempts, $decayMinutes]).'|';
        }

        return parent::handle($request, $next, $maxAttempts, $decayMinutes, $prefix);
    }
}
