<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** The devices signed in to this account: see them, sign one out, or all the others. */
class SessionsController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $current = $request->user()->currentAccessToken()?->id;
        $sessions = $request->user()->tokens()->orderByDesc('last_used_at')->orderByDesc('id')->limit(50)
            ->get(['id', 'name', 'last_used_at', 'created_at'])
            ->map(fn ($token) => ['id' => $token->id, 'device' => $token->name, 'current' => $token->id === $current,
                'last_used_at' => $token->last_used_at?->toIso8601String(), 'created_at' => $token->created_at?->toIso8601String()]);

        return response()->json(['data' => $sessions]);
    }

    public function destroy(Request $request, int $id): JsonResponse
    {
        $request->user()->tokens()->whereKey($id)->delete();

        return response()->json(['ok' => true]);
    }

    public function others(Request $request): JsonResponse
    {
        $current = $request->user()->currentAccessToken()?->id;
        $request->user()->tokens()->when($current !== null, fn ($query) => $query->whereKeyNot($current))->delete();

        return response()->json(['ok' => true]);
    }
}
