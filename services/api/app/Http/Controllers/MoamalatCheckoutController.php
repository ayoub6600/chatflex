<?php

namespace App\Http\Controllers;

use App\Domains\Billing\Moamalat\MoamalatPayments;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\URL;

/**
 * Our hosted checkout page and the signed endpoints it reports the Lightbox's outcome to.
 * Every URL is a short-lived signed link minted by the signed-in API. Nothing here grants a plan:
 * complete() keeps the page's answer as evidence and asks the gateway's own record.
 */
class MoamalatCheckoutController extends Controller
{
    public function __construct(private MoamalatPayments $payments) {}

    public function show(Request $request, string $payment): Response
    {
        $row = $this->payments->find($payment) ?? abort(404);
        $state = match (true) {
            $row->status === MoamalatPayments::PAID => 'already_paid',
            ! $this->payments->available() => 'unavailable',
            $row->status !== MoamalatPayments::PENDING => 'closed',
            default => 'ready',
        };
        $data = ['state' => $state, 'checkout' => null, 'domain' => null, 'urls' => null, 'reference' => $row->merchant_reference,
            'amount' => rtrim(rtrim(number_format($row->amount_minor / 1000, 3, '.', ''), '0'), '.')];
        if ($state === 'ready') {
            $expires = Carbon::createFromTimestamp((int) $request->query('expires', now()->addMinutes(30)->timestamp));
            $sign = fn (string $name) => url(URL::temporarySignedRoute($name, $expires, ['payment' => $row->id], false));
            $data = array_merge($data, [
                'checkout' => $this->payments->checkoutParameters($row),
                'domain' => rtrim((string) config('moamalat.domain'), '/'),
                'urls' => ['complete' => $sign('payments.moamalat.complete'), 'failed' => $sign('payments.moamalat.failed'), 'cancel' => $sign('payments.moamalat.cancel')],
            ]);
        }

        return response()->view('payments.moamalat', $data)
            // The production gateway refuses a checkout whose iframe carries a Referer for our domain.
            ->header('Referrer-Policy', 'same-origin')
            ->header('Cache-Control', 'no-store, private')
            ->header('X-Robots-Tag', 'noindex, nofollow');
    }

    public function complete(Request $request, string $payment): JsonResponse
    {
        $row = $this->payments->find($payment) ?? abort(404);
        $payload = $request->json()->all() ?: $request->except(['signature', 'expires']);
        unset($payload['signature'], $payload['expires']);

        return $this->answer($this->payments->complete($row, is_array($payload) ? $payload : []));
    }

    public function failed(string $payment): JsonResponse
    {
        return $this->answer($this->payments->markUnpaid($this->payments->find($payment) ?? abort(404), MoamalatPayments::FAILED, 'page_error'));
    }

    public function cancel(string $payment): JsonResponse
    {
        return $this->answer($this->payments->markUnpaid($this->payments->find($payment) ?? abort(404), MoamalatPayments::CANCELLED, 'cancelled_by_user'));
    }

    private function answer(object $row): JsonResponse
    {
        return response()->json(['status' => $row->status, 'paid' => $row->status === MoamalatPayments::PAID]);
    }
}
