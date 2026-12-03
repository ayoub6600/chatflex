<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Billing\Wallet;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class BillingController extends Controller
{
    public function plans(): JsonResponse
    {
        return response()->json(['data' => DB::table('plans')->where('active', true)->orderBy('price_minor')->get()
            ->map(fn ($plan) => Wallet::planShape($plan))]);
    }

    public function wallet(Request $request, Wallet $wallet): JsonResponse
    {
        return response()->json(['data' => $wallet->summary($request->user()->id)])->header('Cache-Control', 'no-store');
    }

    public function redeem(Request $request, Wallet $wallet): JsonResponse
    {
        $data = $request->validate(['code' => ['required', 'string', 'max:40']]);
        $digits = $wallet->normalizeCode($data['code']);
        if ($digits === null) {
            return $this->unavailable();
        }
        $userId = $request->user()->id;
        $subscriptionId = DB::transaction(function () use ($wallet, $digits, $userId) {
            $card = DB::table('recharge_cards')->where('code_hash', $wallet->hashCode($digits))->lockForUpdate()->first();
            if (! $card || $card->status !== 'unused') {
                return null;
            }
            $plan = DB::table('plans')->where('id', $card->plan_id)->first();
            $subscriptionId = $wallet->grant($userId, $plan, 'card', 'card:'.$card->id, null);
            DB::table('recharge_cards')->where('id', $card->id)->update([
                'status' => 'redeemed', 'redeemed_by' => $userId, 'redeemed_at' => now(),
                'subscription_id' => $subscriptionId, 'updated_at' => now(),
            ]);

            return $subscriptionId;
        });
        if ($subscriptionId === null) {
            return $this->unavailable();
        }

        return response()->json(['data' => $wallet->summary($userId)], 201)->header('Cache-Control', 'no-store');
    }

    private function unavailable(): JsonResponse
    {
        return response()->json(['code' => 'card_unavailable', 'message' => 'This card number is not valid or was already used.'], 422)
            ->header('Cache-Control', 'no-store');
    }
}
