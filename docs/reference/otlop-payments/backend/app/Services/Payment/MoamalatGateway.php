<?php

namespace App\Services\Payment;

use Carbon\Carbon;
use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * What Moamalat itself says about a payment: the documented Data Service "FilterTransactions"
 * (docs.moamalat.net/filter-api.html), queried server to server with our merchant/terminal and a
 * SecureHash over DateTimeLocalTrxn + MerchantId + TerminalId. Read-only: it can never move money.
 *
 * The API wants a DateTimeLocalTrxn (YYMMDDHHMMSS) unique per terminal request, so requests from
 * this server are serialised and never share a second.
 *
 * Ported from the Taxista backend, where it is verified against the live gateway (2026-11-02).
 */
class MoamalatGateway
{
    private const LOCK_FILE = 'framework/moamalat-filter.lock';

    public function __construct(private MoamalatTopUpService $topUps)
    {
    }

    /**
     * Every gateway transaction carrying this merchant reference.
     *
     * @return array{ok: bool, error: ?string, transactions: array<int, array{status: string, type: string, amount_minor: ?int, currency: ?string, transaction_id: ?string, at: ?string, refundable: ?bool}>}
     */
    public function transactionsFor(string $merchantReference, Carbon $since): array
    {
        if (! $this->topUps->isConfigured()) {
            return ['ok' => false, 'error' => 'gateway_not_configured', 'transactions' => []];
        }

        $mid = (string) config('moamalat.merchant_id');
        $tid = (string) config('moamalat.terminal_id');

        return $this->serialised(function (string $stamp) use ($merchantReference, $since, $mid, $tid) {
            try {
                $response = Http::timeout((int) config('moamalat.query_timeout', 20))
                    ->acceptJson()
                    ->post(rtrim((string) config('moamalat.query_base'), '/').'/cube/paylink.svc/api/FilterTransactions', [
                        'MerchantReference' => $merchantReference,
                        'TerminalId' => $tid,
                        'MerchantId' => $mid,
                        'DisplayLength' => '20',
                        'DisplayStart' => '0',
                        'DateTimeLocalTrxn' => $stamp,
                        'DateFrom' => $since->copy()->timezone((string) config('moamalat.timezone'))->subDay()->format('Ymd'),
                        'DateTo' => Carbon::now((string) config('moamalat.timezone'))->addDay()->format('Ymd'),
                        'SecureHash' => $this->topUps->sign(['DateTimeLocalTrxn' => $stamp, 'MerchantId' => $mid, 'TerminalId' => $tid]),
                    ]);
            } catch (Throwable $e) {
                return ['ok' => false, 'error' => 'unreachable', 'transactions' => []];
            }

            $json = $response->json();
            if (! $response->successful() || ! is_array($json)) {
                return ['ok' => false, 'error' => 'http_'.$response->status(), 'transactions' => []];
            }
            if (($json['Success'] ?? false) !== true) {
                return ['ok' => false, 'error' => 'refused:'.mb_substr((string) ($json['Message'] ?? ''), 0, 80), 'transactions' => []];
            }

            $out = [];
            foreach ((array) ($json['Transactions'] ?? []) as $day) {
                foreach ((array) ($day['DateTransactions'] ?? []) as $t) {
                    if (! is_array($t) || (string) ($t['MerchantReference'] ?? '') !== $merchantReference) {
                        continue;
                    }
                    $amount = (string) ($t['AmountTrxn'] ?? $t['Amnt'] ?? '');
                    $out[] = [
                        'status' => strtolower(trim((string) ($t['Status'] ?? ''))),
                        'type' => strtolower(trim((string) ($t['TransType'] ?? ''))),
                        'amount_minor' => ctype_digit($amount) ? (int) $amount : null,
                        'currency' => isset($t['Currency']) ? strtoupper(trim((string) $t['Currency'])) : null,
                        'transaction_id' => isset($t['TransactionId']) ? (string) $t['TransactionId'] : null,
                        'at' => isset($t['TxnDateTime']) ? preg_replace('/\s+/', ' ', (string) $t['TxnDateTime']) : null,
                        'refundable' => isset($t['IsRefundEnabled']) ? (bool) $t['IsRefundEnabled'] : null,
                    ];
                }
            }

            return ['ok' => true, 'error' => null, 'transactions' => $out];
        });
    }

    /** The wall clock (never a test's frozen time), as the gateway wants it. */
    private function stamp(): string
    {
        return (new \DateTime('now', new \DateTimeZone((string) config('moamalat.timezone'))))->format('ymdHis');
    }

    /** One request at a time from this server, each with a timestamp no earlier request used. */
    private function serialised(callable $fn): array
    {
        $path = storage_path(self::LOCK_FILE);
        $handle = config('moamalat.unique_stamps', true) ? @fopen($path, 'c+') : false;
        if ($handle === false) {
            return $fn($this->stamp());
        }
        try {
            $deadline = microtime(true) + 15;
            while (! flock($handle, LOCK_EX | LOCK_NB)) {
                if (microtime(true) > $deadline) {
                    return ['ok' => false, 'error' => 'busy', 'transactions' => []];
                }
                usleep(100000);
            }
            rewind($handle);
            $last = trim((string) stream_get_contents($handle));
            $stamp = $this->stamp();
            while ($stamp <= $last) {
                usleep(250000);
                $stamp = $this->stamp();
            }
            ftruncate($handle, 0);
            rewind($handle);
            fwrite($handle, $stamp);
            fflush($handle);

            return $fn($stamp);
        } finally {
            flock($handle, LOCK_UN);
            fclose($handle);
        }
    }
}
