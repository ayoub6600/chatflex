<?php

namespace App\Http\Controllers;

use Illuminate\Http\Request;

class MoamalatPaymentController extends Controller
{
    private function hexToStr($hex)
    {
        $str = '';
        for ($i = 0; $i < strlen($hex); $i += 2) {
            $str .= chr(hexdec($hex[$i] . $hex[$i + 1]));
        }
        return $str;
    }

    private function generateSecureHash($amount, $dateTime, $merchantId, $terminalId, $ref, $secretKeyHex)
    {
        $key = $this->hexToStr($secretKeyHex);
        $msg = "Amount={$amount}&DateTimeLocalTrxn={$dateTime}&MerchantId={$merchantId}&MerchantReference={$ref}&TerminalId={$terminalId}";
        return strtoupper(hash_hmac('sha256', $msg, $key));
    }

    /**
     * Flutter WebView will call this route
     * Example: /api/initiate-payment?amount=100.0&order_id=123&user_id=5
     */
    public function apiPayment(Request $request)
    {
        // Audit finding (2026-08-04, item 7): these used to be hardcoded
        // literals right here, committed to source control. Now read from
        // config/services.php -> .env (see MOAMALAT_MERCHANT_ID/
        // MOAMALAT_TERMINAL_ID/MOAMALAT_SECRET_KEY), same as every other
        // third-party credential in this app.
        $merchantId = config('services.moamalat.merchant_id');
        $terminalId = config('services.moamalat.terminal_id');
        $secretKeyHex = config('services.moamalat.secret_key');

        if (!$merchantId || !$terminalId || !$secretKeyHex) {
            abort(500, 'Moamalat payment gateway is not configured.');
        }

        // Get request data
        $amountLYD = $request->input('amount', 10.0); // in LYD
        $orderId = $request->input('order_id', 'TEMP');
        $userId = $request->input('user_id', '0');

        // Convert to fils (1 LYD = 1000 fils)
        $amount = intval($amountLYD * 1000);

        // Generate reference and timestamp
        $ref = 'OTL-' . $userId . '-' . $orderId . '-' . time();
        $dateTime = now()->format('YmdHis');

        // Generate secure hash
        $secureHash = $this->generateSecureHash($amount, $dateTime, $merchantId, $terminalId, $ref, $secretKeyHex);

        // Return the view with Lightbox
        return view('payments.lightbox', [
            'merchantId' => $merchantId,
            'terminalId' => $terminalId,
            'amount' => $amount,
            'ref' => $ref,
            'dateTime' => $dateTime,
            'secureHash' => $secureHash
        ]);
    }
    
    public function testPayment(Request $request)
    {
        return $request;
    }

    /**
     * (Optional) success page after redirect from Lightbox
     */
    public function handleSuccess(Request $request)
    {
        $ref = $request->query('ref');
        return response("payment completed for reference: {$ref}", 200);
    }
}
