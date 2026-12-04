<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Billing\Referrals;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class ReferralController extends Controller
{
    public function show(Request $request, Referrals $referrals): JsonResponse
    {
        return response()->json(['data' => $referrals->summary($request->user()->id)])->header('Cache-Control', 'no-store');
    }

    public function store(Request $request, Referrals $referrals): JsonResponse
    {
        $data = $request->validate(['code' => ['required', 'string', 'max:20']]);
        $problem = $referrals->join($request->user()->id, $data['code']);
        if ($problem !== null) {
            return response()->json(['code' => $problem], 422)->header('Cache-Control', 'no-store');
        }

        return response()->json(['data' => $referrals->summary($request->user()->id)], 201)->header('Cache-Control', 'no-store');
    }
}
