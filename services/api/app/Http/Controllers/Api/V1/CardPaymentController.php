<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Billing\Moamalat\MoamalatPayments;
use App\Domains\Billing\Wallet;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\URL;

/**
 * The app's side of buying a plan with a bank card (Moamalat). It only starts a payment and
 * reports its status; the plan is granted after the gateway's own record confirms the payment.
 */
class CardPaymentController extends Controller
{
    public function options(MoamalatPayments $payments): JsonResponse
    {
        return response()->json(['data' => ['moamalat' => $payments->available()]])->header('Cache-Control', 'no-store');
    }

    public function start(Request $request, MoamalatPayments $payments): JsonResponse
    {
        $data = $request->validate(['plan' => ['required', 'string', 'max:40']]);
        $payment = $payments->start($request->user()->id, $data['plan']);
        if ($payment === null) {
            return response()->json(['code' => 'card_payment_unavailable', 'message' => 'Card payment is not available for this plan right now.'], 422);
        }
        $page = URL::temporarySignedRoute('payments.moamalat.page', now()->addMinutes((int) config('moamalat.page_ttl_minutes', 30)), ['payment' => $payment->id], false);

        return response()->json(['data' => $this->shape($payment) + ['payment_url' => url($page)]], 201)->header('Cache-Control', 'no-store');
    }

    public function status(Request $request, MoamalatPayments $payments, Wallet $wallet, string $payment): JsonResponse
    {
        $row = $payments->find($payment);
        if (! $row || (int) $row->user_id !== $request->user()->id) {
            return response()->json(['code' => 'not_found', 'message' => 'Payment not found.'], 404);
        }
        $row = $payments->refreshForApp($row);

        return response()->json(['data' => $this->shape($row) + ['wallet' => $wallet->summary($request->user()->id)]])
            ->header('Cache-Control', 'no-store');
    }

    /** @return array<string, mixed> */
    private function shape(object $payment): array
    {
        return [
            'id' => $payment->id, 'reference' => $payment->merchant_reference, 'status' => $payment->status,
            'paid' => $payment->status === MoamalatPayments::PAID,
            'amount_minor' => (int) $payment->amount_minor, 'currency' => $payment->currency,
        ];
    }
}
