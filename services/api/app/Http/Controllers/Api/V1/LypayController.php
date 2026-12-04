<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Billing\LypayTransfers;
use App\Http\Controllers\Controller;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * Buying a plan by bank transfer (LYPay): the account to transfer to, and sending the receipt.
 * Nothing here grants a plan; the owner approves in the console.
 */
class LypayController extends Controller
{
    public function show(Request $request, LypayTransfers $transfers): JsonResponse
    {
        $settings = $transfers->settings();
        $userId = $request->user()->id;

        return response()->json(['data' => [
            'available' => $transfers->available(),
            'account' => $transfers->available() ? array_diff_key($settings, ['enabled' => true]) : null,
            'open_request' => $transfers->present($transfers->openRequest($userId)),
            'last_request' => $transfers->present($transfers->latest($userId)),
        ]])->header('Cache-Control', 'no-store');
    }

    public function store(Request $request, LypayTransfers $transfers): JsonResponse
    {
        if (! $transfers->available()) {
            return response()->json(['code' => 'lypay_unavailable', 'message' => 'Bank transfer is not available right now.'], 422);
        }
        $data = $request->validate([
            'plan' => ['required', 'string', 'max:40'],
            'receipt' => ['required', 'file', 'max:'.intdiv(LypayTransfers::MAX_BYTES, 1024)],
        ]);
        try {
            $row = $transfers->submit($request->user()->id, $data['plan'], $data['receipt']);
        } catch (UniqueConstraintViolationException) {
            return response()->json(['code' => 'open_request_exists', 'message' => 'You already have a transfer waiting for review.',
                'data' => ['request' => $transfers->present($transfers->openRequest($request->user()->id))]], 409);
        }
        if ($row === null) {
            return response()->json(['code' => 'invalid_receipt', 'message' => 'Attach the transfer screenshot (JPG, PNG, HEIC or WEBP, up to 10 MB).'], 422);
        }

        return response()->json(['data' => ['request' => $transfers->present($row)]], 201)->header('Cache-Control', 'no-store');
    }
}
