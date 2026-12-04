<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class PushDeviceController extends Controller
{
    /** Saves this phone's Apple push token for the signed-in customer. */
    public function store(Request $request): JsonResponse
    {
        $data = $request->validate([
            'token' => ['required', 'string', 'regex:/^[0-9a-fA-F]{64,200}$/'],
            'environment' => ['required', 'in:sandbox,production'],
            'locale' => ['sometimes', 'in:ar,en'],
        ]);
        $token = strtolower($data['token']);
        // A phone that changes account follows the account now signed in.
        DB::table('push_devices')->updateOrInsert(['token' => $token], [
            'user_id' => $request->user()->id, 'platform' => 'ios', 'environment' => $data['environment'],
            'locale' => $data['locale'] ?? 'ar', 'last_seen_at' => now(), 'updated_at' => now(), 'created_at' => now(),
        ]);

        return response()->json(['data' => ['registered' => true]]);
    }

    /** Forgets this phone (on sign-out). */
    public function destroy(Request $request): JsonResponse
    {
        $data = $request->validate(['token' => ['required', 'string', 'max:200']]);
        DB::table('push_devices')->where('user_id', $request->user()->id)->where('token', strtolower($data['token']))->delete();

        return response()->json(null, 204);
    }
}
