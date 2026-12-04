<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\OtlopUser;
use App\Models\WalletTopup;
use App\Services\Payment\MoamalatTopUpService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\URL;
use InvalidArgumentException;

/**
 * App-facing side of the bank-card (Moamalat) wallet top-up, same contract as the Taxista apps use:
 *   GET  /api/payment/moamalat/options
 *   POST /api/payment/moamalat/initiate        {"amount": 25}
 *   GET  /api/payment/moamalat/{topup}/status
 * It only starts a top-up and reports its status. The wallet is credited by the server after the gateway's own record
 * confirms the payment (MoamalatTopUpService::verify), never by a call from here.
 */
class MoamalatTopUpController extends Controller
{
    public function __construct(private MoamalatTopUpService $topUps)
    {
    }

    public function options(Request $request): JsonResponse
    {
        $user = $request->user();
        if (! $user instanceof OtlopUser) {
            return $this->ok(['available' => false, 'currency' => (string) config('moamalat.currency', 'LYD'), 'min_amount' => 0, 'max_amount' => 0, 'card_on_file' => false]);
        }

        return $this->ok($this->topUps->options($user));
    }

    public function initiate(Request $request): JsonResponse
    {
        $user = $request->user();
        if (! $user instanceof OtlopUser || ! $this->topUps->isOfferedTo($user)) {
            return $this->fail(403, 'moamalat_unavailable', 'الدفع بالبطاقة البنكية غير متاح حالياً.');
        }

        $amount = $request->input('amount');
        if ($amount === null || $amount === '' || ! is_numeric($amount) || (float) $amount <= 0) {
            return $this->fail(422, 'invalid_amount', 'أدخل مبلغاً صحيحاً.');
        }

        try {
            $topup = $this->topUps->initiate($user, $amount);
        } catch (InvalidArgumentException $e) {
            if ($e->getMessage() === 'unavailable') {
                return $this->fail(403, 'moamalat_unavailable', 'الدفع بالبطاقة البنكية غير متاح حالياً.');
            }
            if ($e->getMessage() === 'amount_range') {
                return $this->fail(422, 'amount_out_of_range', sprintf(
                    'المبلغ يجب أن يكون بين %s و %s د.ل.',
                    $this->plain((float) config('moamalat.min_amount')),
                    $this->plain((float) config('moamalat.max_amount'))
                ));
            }

            return $this->fail(422, 'invalid_amount', 'أدخل مبلغاً صحيحاً (بحد أقصى رقمين بعد الفاصلة).');
        }

        $expires = now()->addMinutes((int) config('moamalat.page_ttl_minutes', 30));
        // relative signature: valid whatever scheme/host the proxy in front of PHP reports
        $relative = URL::temporarySignedRoute('payments.moamalat.page', $expires, ['topup' => $topup->id], false);

        return $this->ok([
            'topup_id' => $topup->id,
            'reference' => $topup->merchant_reference,
            'amount' => (float) $topup->amount,
            'currency' => $topup->currency,
            'status' => $topup->status,
            'payment_url' => url($relative),
        ]);
    }

    public function status(Request $request, string $topup): JsonResponse
    {
        $user = $request->user();
        $row = $user instanceof OtlopUser
            ? WalletTopup::where('id', $topup)->where('user_id', $user->id)->first()
            : null;
        if (! $row) {
            return $this->fail(404, 'topup_not_found', 'لم يتم العثور على عملية الشحن.');
        }

        // «تحقق مرة أخرى» and the app's own polling land here: an unsettled top-up is checked with the gateway itself
        // (rate-limited), and credited once if the gateway approved it.
        $row = $this->topUps->refreshForApp($row);

        return $this->ok([
            'topup_id' => $row->id,
            'reference' => $row->merchant_reference,
            'status' => $row->status,
            'credited' => $row->status === WalletTopup::PAID,
            'amount' => (float) $row->amount,
            'currency' => $row->currency,
            'wallet_amount' => (float) OtlopUser::where('id', $user->id)->value('wallet_amount'),
        ]);
    }

    private function ok(array $data): JsonResponse
    {
        return response()->json(['success' => true, 'message' => 'success', 'data' => $data]);
    }

    private function fail(int $status, string $reason, string $message): JsonResponse
    {
        return response()->json(['success' => false, 'reason' => $reason, 'message' => $message, 'status_code' => $status], $status);
    }

    private function plain(float $value): string
    {
        return rtrim(rtrim(number_format($value, 2, '.', ''), '0'), '.');
    }
}
