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
            // Laravel has no 'scalar' rule (it threw, so every report came back as 500).
            'context.*' => ['nullable', fn (string $attribute, mixed $value, \Closure $fail) => is_scalar($value) ? null : $fail('Context values must be plain.')],
        ]);
        $user = Auth::guard('sanctum')->user();
        AppErrors::record('app', $data['kind'], $data['code'] ?? null, $data['message'] ?? null,
            collect($data['context'] ?? [])->map(fn ($value, $key) => is_string($value) ? mb_substr($value, 0, $key === 'stack' ? 1500 : 200) : $value)->all(),
            $user?->id, $data['platform'] ?? null, $data['app_version'] ?? null);

        return response()->json(['ok' => true], 202);
    }
}
