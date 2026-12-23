<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\NanoLibo\Samples;
use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** «ساعد ليبو يتعلّم من صوري»: off by default, and turning it off deletes what was collected. */
class TrainingConsentController extends Controller
{
    public function show(Request $request): JsonResponse
    {
        return $this->answer($request->user());
    }

    public function update(Request $request, Samples $samples): JsonResponse
    {
        $on = (bool) $request->validate(['enabled' => ['required', 'boolean']])['enabled'];
        abort_if($on && Samples::minor($request->user()->id), 403, 'This setting is for adults only.');
        $samples->consent($request->user(), $on);

        return $this->answer($request->user()->refresh());
    }

    private function answer(User $user): JsonResponse
    {
        return response()->json(['data' => [
            'enabled' => $user->train_consent_at !== null,
            'available' => ! Samples::minor($user->id),
            'consented_at' => $user->train_consent_at?->toIso8601String(),
            'pictures' => DB::table('nano_libo_samples')->where('user_id', $user->id)->where('source', 'customer')->count(),
        ]])->header('Cache-Control', 'no-store');
    }
}
