<?php

namespace App\Domains\Billing\Moamalat;

use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * What Moamalat itself says about a payment: the Data Service "FilterTransactions", asked
 * server to server with a SecureHash over DateTimeLocalTrxn + MerchantId + TerminalId.
 * Read-only: it can never move money. Ported from the Otlop backend (itself from Taxista).
 *
 * The gateway wants a DateTimeLocalTrxn unique per terminal request. Requests from this server
 * are serialised, and because Otlop shares the terminal, a refused request is tried once more
 * a second later with a fresh stamp.
 */
class MoamalatGateway
{
    private const LOCK_FILE = 'framework/moamalat-filter.lock';

    /**
     * @return array{ok: bool, error: ?string, transactions: list<array{status: string, type: string, amount_minor: ?int, currency: ?string, transaction_id: ?string, at: ?string}>}
     */
    public function transactionsFor(string $merchantReference, Carbon $since): array
    {
        $answer = $this->serialised(fn (string $stamp) => $this->query($merchantReference, $since, $stamp));
        if (! $answer['ok'] && str_starts_with((string) $answer['error'], 'refused')) {
            $answer = $this->serialised(fn (string $stamp) => $this->query($merchantReference, $since, $stamp));
        }

        return $answer;
    }

    /** @return array{ok: bool, error: ?string, transactions: list<array<string, mixed>>} */
    private function query(string $merchantReference, Carbon $since, string $stamp): array
    {
        $mid = (string) config('moamalat.merchant_id');
        $tid = (string) config('moamalat.terminal_id');
        $zone = (string) config('moamalat.timezone');
        try {
            $response = Http::timeout((int) config('moamalat.query_timeout', 20))->acceptJson()
                ->post(rtrim((string) config('moamalat.query_base'), '/').'/cube/paylink.svc/api/FilterTransactions', [
                    'MerchantReference' => $merchantReference,
                    'TerminalId' => $tid,
                    'MerchantId' => $mid,
                    'DisplayLength' => '20',
                    'DisplayStart' => '0',
                    'DateTimeLocalTrxn' => $stamp,
                    'DateFrom' => $since->copy()->timezone($zone)->subDay()->format('Ymd'),
                    'DateTo' => Carbon::now($zone)->addDay()->format('Ymd'),
                    'SecureHash' => MoamalatSigner::sign(['DateTimeLocalTrxn' => $stamp, 'MerchantId' => $mid, 'TerminalId' => $tid]),
                ]);
        } catch (Throwable) {
            return ['ok' => false, 'error' => 'unreachable', 'transactions' => []];
        }
        $json = $response->json();
        if (! $response->successful() || ! is_array($json)) {
            return ['ok' => false, 'error' => 'http_'.$response->status(), 'transactions' => []];
        }
        if (($json['Success'] ?? false) !== true) {
            return ['ok' => false, 'error' => 'refused:'.mb_substr((string) ($json['Message'] ?? ''), 0, 80), 'transactions' => []];
        }

        $found = [];
        foreach ((array) ($json['Transactions'] ?? []) as $day) {
            foreach ((array) ($day['DateTransactions'] ?? []) as $transaction) {
                if (! is_array($transaction) || (string) ($transaction['MerchantReference'] ?? '') !== $merchantReference) {
                    continue;
                }
                $amount = (string) ($transaction['AmountTrxn'] ?? $transaction['Amnt'] ?? '');
                $found[] = [
                    'status' => strtolower(trim((string) ($transaction['Status'] ?? ''))),
                    'type' => strtolower(trim((string) ($transaction['TransType'] ?? ''))),
                    'amount_minor' => ctype_digit($amount) ? (int) $amount : null,
                    'currency' => isset($transaction['Currency']) ? strtoupper(trim((string) $transaction['Currency'])) : null,
                    'transaction_id' => isset($transaction['TransactionId']) ? (string) $transaction['TransactionId'] : null,
                    'at' => isset($transaction['TxnDateTime']) ? (string) $transaction['TxnDateTime'] : null,
                ];
            }
        }

        return ['ok' => true, 'error' => null, 'transactions' => $found];
    }

    /** The wall clock (never a test's frozen time), as the gateway wants it. */
    private function stamp(): string
    {
        return (new \DateTime('now', new \DateTimeZone((string) config('moamalat.timezone'))))->format('ymdHis');
    }

    /**
     * One request at a time from this server, each with a stamp no earlier request used.
     *
     * @param  callable(string): array{ok: bool, error: ?string, transactions: list<array<string, mixed>>}  $request
     * @return array{ok: bool, error: ?string, transactions: list<array<string, mixed>>}
     */
    private function serialised(callable $request): array
    {
        $handle = @fopen(storage_path(self::LOCK_FILE), 'c+');
        if ($handle === false) {
            return $request($this->stamp());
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

            return $request($stamp);
        } finally {
            flock($handle, LOCK_UN);
            fclose($handle);
        }
    }
}
