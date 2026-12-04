<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\OtlopUser;
use App\Services\Payment\LypayException;
use App\Services\Payment\LypayReceiptStore;
use App\Services\Payment\LypayTopUpService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\UploadedFile;

/**
 * «شحن بتحويل LYPay» for the customer app:
 *   GET  /api/payment/lypay               the company account, the minimum, the request still open
 *   POST /api/payment/lypay               multipart: amount, receipt (+ ocr_amount, ocr_reference read on the phone)
 *   GET  /api/payment/lypay/{reference}   one request (owner only)
 * Nothing here credits a wallet: an admin approves in Otlop Admin (LypayTopUpAdminController).
 */
class LypayTopUpController extends Controller
{
    public function __construct(private LypayTopUpService $topups)
    {
    }

    public function show(Request $request): JsonResponse
    {
        $user = $request->user();
        if (! $user instanceof OtlopUser) {
            return $this->unavailable();
        }

        return $this->ok($this->topups->forCustomer($user));
    }

    public function store(Request $request): JsonResponse
    {
        $user = $request->user();
        if (! $this->topups->isOfferedTo($user)) {
            return $this->unavailable();
        }

        $amount = $request->input('amount');
        if ($amount === null || $amount === '' || ! is_numeric($amount) || (float) $amount <= 0
            || abs(round((float) $amount, 2) - (float) $amount) > 0.000001 || (float) $amount >= 1e9) {
            return $this->fail(422, 'invalid_amount', 'اكتب المبلغ الذي حوّلته (رقم صحيح، بحد أقصى رقمين بعد الفاصلة).');
        }
        $amount = round((float) $amount, 2);

        $receipt = $request->file('receipt');
        // the file's own bytes decide what it is (LypayReceiptStore), never its name or the declared type
        if (! $receipt instanceof UploadedFile || ! $receipt->isValid() || (int) $receipt->getSize() > LypayReceiptStore::MAX_BYTES) {
            return $this->invalidReceipt();
        }

        $min = $this->topups->settings()['min_amount'];
        if ($amount < $min) {
            return $this->fail(422, 'amount_too_low', 'أقل مبلغ للشحن بتحويل LYPay هو '.$this->topups->plain($min).' د.ل.');
        }

        $ocrAmount = $request->input('ocr_amount');
        $ocrAmount = is_numeric($ocrAmount) && (float) $ocrAmount > 0 && (float) $ocrAmount < 1e9 ? round((float) $ocrAmount, 2) : null;
        $ocrReference = trim(preg_replace('/[\x00-\x1F\x7F]+/u', ' ', (string) $request->input('ocr_reference', '')));
        $ocrReference = $ocrReference !== '' ? mb_substr($ocrReference, 0, 60) : null;

        try {
            $row = $this->topups->submit($user, $amount, $receipt, $ocrAmount, $ocrReference);
        } catch (LypayException $e) {
            if ($e->reason === 'open_request_exists') {
                return $this->fail(409, 'open_request_exists', 'عندك طلب شحن قيد المراجعة. انتظر نتيجته قبل إرسال طلب جديد.',
                    $e->topup ? ['request' => $this->topups->present($e->topup)] : null);
            }

            return $this->invalidReceipt();
        }

        return response()->json(['success' => true, 'message' => 'استلمنا طلبك، وسنراجع التحويل ونشحن محفظتك.',
            'data' => ['request' => $this->topups->present($row)]], 201);
    }

    public function status(Request $request, string $reference): JsonResponse
    {
        $user = $request->user();
        $row = $user instanceof OtlopUser ? $this->topups->findForCustomer($user, $reference) : null;
        if (! $row) {
            return $this->fail(404, 'not_found', 'لم يتم العثور على طلب الشحن.');
        }

        return $this->ok(['request' => $this->topups->present($row)]);
    }

    private function unavailable(): JsonResponse
    {
        return $this->fail(403, 'unavailable', 'الشحن بتحويل LYPay غير متاح حاليًا.');
    }

    private function invalidReceipt(): JsonResponse
    {
        return $this->fail(422, 'invalid_receipt', 'أرفق صورة التحويل (JPG أو PNG أو HEIC أو WEBP، حتى 10 ميغابايت).');
    }

    private function ok(array $data): JsonResponse
    {
        return response()->json(['success' => true, 'message' => 'success', 'data' => $data]);
    }

    private function fail(int $status, string $reason, string $message, ?array $data = null): JsonResponse
    {
        return response()->json(['success' => false, 'reason' => $reason, 'message' => $message, 'status_code' => $status]
            + ($data !== null ? ['data' => $data] : []), $status);
    }
}
