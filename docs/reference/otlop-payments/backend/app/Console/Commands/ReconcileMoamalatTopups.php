<?php

namespace App\Console\Commands;

use App\Models\WalletTopup;
use App\Services\Payment\MoamalatGateway;
use App\Services\Payment\MoamalatTopUpService;
use Carbon\Carbon;
use Illuminate\Console\Command;

/**
 * Bank-card top-ups that are not settled yet, checked with the gateway's own record on a backing-off schedule
 * (1, 2, 5, 10 ... minutes, then daily for a few days): a payment the gateway approved is credited once, a declined or
 * never-made one is closed, one the page called complete but the gateway does not show is flagged for review.
 * --dry-run only asks the gateway and prints; it writes nothing.
 */
class ReconcileMoamalatTopups extends Command
{
    protected $signature = 'moamalat:reconcile {--all : also rows older than 3 days} {--limit=25} {--dry-run}';

    protected $description = 'Check unsettled bank-card wallet top-ups with the gateway and settle them safely';

    public function handle(MoamalatTopUpService $topUps, MoamalatGateway $gateway): int
    {
        if (! $topUps->isConfigured()) {
            $this->info('Moamalat is not configured; nothing checked.');

            return self::SUCCESS;
        }

        $rows = WalletTopup::query()
            ->where('gateway', 'moamalat')
            ->where('status', '!=', WalletTopup::PAID)
            ->whereNull('resolution')
            ->where('gateway_check_count', '<', (int) config('moamalat.max_checks', 200))
            ->where(function ($q) {
                // a decline or a top-up the gateway never saw is final
                $q->whereNull('failure_reason')->orWhereNotIn('failure_reason', MoamalatTopUpService::FINAL_FAILURES);
            })
            ->when(! $this->option('all'), function ($q) {
                $q->where('created_at', '>=', Carbon::now()->subDays(3))
                    ->where(function ($w) {
                        $w->whereNull('next_check_at')->orWhere('next_check_at', '<=', Carbon::now());
                    });
            })
            ->orderBy('created_at')
            ->limit(max(1, (int) $this->option('limit')))
            ->get();

        foreach ($rows as $row) {
            if ($this->option('dry-run')) {
                $answer = $gateway->transactionsFor($row->merchant_reference, Carbon::parse($row->created_at));
                $seen = $answer['ok']
                    ? (collect($answer['transactions'])->map(fn ($t) => $t['type'].'/'.$t['status'].' '.$t['amount_minor'].' '.$t['currency'].' '.$t['at'])->implode('; ') ?: 'no transaction at the gateway')
                    : 'gateway error: '.$answer['error'];
                $this->line($row->merchant_reference.'  ours='.$row->status.'  gateway: '.$seen);
                continue;
            }
            $after = $topUps->verify($row, 'job');
            $this->line($row->merchant_reference.'  '.$row->status.' -> '.$after->status.'  '.$after->last_check_result);
        }
        $this->info($rows->count().' top-up(s) checked'.($this->option('dry-run') ? ' (dry run, nothing written)' : ''));

        return self::SUCCESS;
    }
}
