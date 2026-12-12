<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Monitoring\AppErrors;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;

/** Problems the app hit on a customer's phone, for the owner's «الأخطاء» page. */
class AppErrorController extends Controller
{
    public function store(Request $request): JsonResponse
    {
        $data = $request->validate([
            'kind' => ['required', 'string', 'max:40'], 'code' => ['nullable', 'string', 'max:80'],
            'message' => ['nullable', 'string', 'max:2000'], 'platform' => ['nullable', 'string', 'max:40'],
            'app_version' => ['nullable', 'string', 'max:40'], 'context' => ['nullable', 'array', 'max:12'],
            'context.*' => ['nullable', 'scalar'],
        ]);
        $user = Auth::guard('sanctum')->user();
        AppErrors::record('app', $data['kind'], $data['code'] ?? null, $data['message'] ?? null,
            array_map(fn ($value) => is_string($value) ? mb_substr($value, 0, 200) : $value, $data['context'] ?? []),
            $user?->id, $data['platform'] ?? null, $data['app_version'] ?? null);

        return response()->json(['ok' => true], 202);
    }
}
