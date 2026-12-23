<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\NanoLibo\TrainingSamples;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * «ساعد ليبو يتعلّم من صوري»: off until the customer turns it on, with a clear yes and their word
 * that they are 18 or older. Turning it off deletes every picture kept for training.
 */
class NanoLiboConsentController extends Controller
{
    public function show(Request $request, TrainingSamples $samples): JsonResponse
    {
        return $this->state($request, $samples);
    }

    public function update(Request $request, TrainingSamples $samples): JsonResponse
    {
        $data = $request->validate([
            'enabled' => ['required', 'boolean'],
            // Turning it on needs both: «I agree» and «I am 18 or older».
            'agreed' => ['required_if_accepted:enabled', 'accepted_if:enabled,true'],
            'adult' => ['required_if_accepted:enabled', 'accepted_if:enabled,true'],
        ]);
        $user = $request->user();
        $deleted = 0;
        if ($data['enabled']) {
            abort_if($samples->likelyMinor((int) $user->id), 403, 'Only for people aged 18 or older.');
            $samples->agree($user);
        } else {
            $deleted = $samples->withdraw($user);
        }

        return $this->state($request, $samples, $deleted);
    }

    private function state(Request $request, TrainingSamples $samples, int $deleted = 0): JsonResponse
    {
        return response()->json(['data' => $samples->state($request->user()->refresh()) + ['deleted' => $deleted]])->header('Cache-Control', 'no-store');
    }
}
