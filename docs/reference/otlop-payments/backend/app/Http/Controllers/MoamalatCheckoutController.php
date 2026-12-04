<?php

namespace App\Http\Controllers;

use App\Models\WalletTopup;
use App\Services\Payment\MoamalatTopUpService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\URL;

/**
 * Our hosted checkout page (opened in the app's web view) and the signed endpoints it reports the gateway's outcome to.
 * Every URL is a short-lived signed link minted by the authenticated API. Nothing here can credit a wallet: complete()
 * only stores the page's answer as evidence and asks the gateway's own record (MoamalatTopUpService::verify).
 */
class MoamalatCheckoutController extends Controller
{
    public function __construct(private MoamalatTopUpService $topUps)
    {
    }

    public function show(Request $request, string $topup)
    {
        $row = WalletTopup::findOrFail($topup);

        $state = match (true) {
            $row->status === WalletTopup::PAID => 'already_paid',
            ! $this->topUps->isConfigured() => 'unavailable',
            $row->status !== WalletTopup::PENDING => 'closed',
            default => 'ready',
        };

        $data = ['state' => $state, 'checkout' => null, 'domain' => null, 'urls' => null];
        if ($state === 'ready') {
            $expires = $request->query('expires');
            $expiresAt = $expires ? \Carbon\Carbon::createFromTimestamp((int) $expires) : now()->addMinutes(30);
            $sign = fn (string $name) => url(URL::temporarySignedRoute($name, $expiresAt, ['topup' => $row->id], false));
            $data = [
                'state' => 'ready',
                'checkout' => $this->topUps->checkoutParameters($row),
                'domain' => rtrim((string) config('moamalat.domain'), '/'),
                'urls' => [
                    'complete' => $sign('payments.moamalat.complete'),
                    'failed' => $sign('payments.moamalat.failed'),
                    'cancel' => $sign('payments.moamalat.cancel'),
                ],
            ];
        }

        return response()
            ->view('payments.moamalat_topup', $data)
            // the production gateway refuses a checkout whose iframe carries a non-empty Referer for our domain
            ->header('Referrer-Policy', 'same-origin')
            ->header('Cache-Control', 'no-store, private')
            ->header('X-Content-Type-Options', 'nosniff')
            ->header('X-Robots-Tag', 'noindex, nofollow');
    }

    public function complete(Request $request, string $topup): JsonResponse
    {
        $row = WalletTopup::findOrFail($topup);
        $payload = $request->json()->all() ?: $request->all();
        unset($payload['signature'], $payload['expires']);

        $row = $this->topUps->complete($row, is_array($payload) ? $payload : []);

        return $this->answer($row);
    }

    public function failed(string $topup): JsonResponse
    {
        return $this->answer($this->topUps->markFailed(WalletTopup::findOrFail($topup)));
    }

    public function cancel(string $topup): JsonResponse
    {
        return $this->answer($this->topUps->markCancelled(WalletTopup::findOrFail($topup)));
    }

    /**
     * Moamalat's Notification service (docs.moamalat.net/notification.html), once Moamalat registers this URL for our
     * terminal. Its SecureHash (Amount, Currency, DateTimeLocalTrxn, MerchantId, TerminalId) proves the sender; even
     * then it only triggers a check with the gateway's own record — it never credits by itself.
     */
    public function notify(Request $request): JsonResponse
    {
        $data = $request->json()->all() ?: $request->all();
        $fields = [];
        foreach (['Amount', 'Currency', 'DateTimeLocalTrxn', 'MerchantId', 'TerminalId'] as $key) {
            $fields[$key] = (string) ($data[$key] ?? '');
        }
        $provided = strtoupper(trim((string) ($data['SecureHash'] ?? '')));
        if (! $this->topUps->isConfigured() || $provided === '' || ! hash_equals($this->topUps->sign($fields), $provided)
            || $fields['MerchantId'] !== (string) config('moamalat.merchant_id') || $fields['TerminalId'] !== (string) config('moamalat.terminal_id')) {
            return response()->json(['Message' => 'Unauthorized', 'Success' => false], 401);
        }

        $row = WalletTopup::where('merchant_reference', (string) ($data['MerchantReference'] ?? ''))->first();
        if ($row) {
            $this->topUps->verify($row, 'notification');
        }

        return response()->json(['Message' => 'Success', 'Success' => true]);
    }

    private function answer(WalletTopup $row): JsonResponse
    {
        return response()->json(['status' => $row->status, 'credited' => $row->status === WalletTopup::PAID]);
    }
}
