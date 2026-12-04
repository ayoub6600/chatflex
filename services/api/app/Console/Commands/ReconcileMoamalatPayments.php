<?php

namespace App\Console\Commands;

use App\Domains\Billing\Moamalat\MoamalatPayments;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;

/**
 * Settles card payments nobody finished: the gateway's notifications go to Otlop's server
 * (shared terminal), so ChatFlex asks the gateway itself on a slowing schedule.
 */
class ReconcileMoamalatPayments extends Command
{
    protected $signature = 'moamalat:reconcile';

    protected $description = 'Ask Moamalat about unsettled card payments and grant the paid plans';

    public function handle(MoamalatPayments $payments): int
    {
        if (! $payments->available()) {
            return self::SUCCESS;
        }
        $due = DB::table('card_payments')
            ->whereIn('status', [MoamalatPayments::PENDING, MoamalatPayments::FAILED, MoamalatPayments::CANCELLED])
            ->where('created_at', '>', now()->subDays(3))
            ->where(fn ($query) => $query->whereNull('next_check_at')->orWhere('next_check_at', '<=', now()))
            ->where(fn ($query) => $query->whereNull('failure_reason')->orWhereNotIn('failure_reason', ['gateway_declined', 'no_payment_at_gateway']))
            ->orderBy('created_at')->limit(30)->get();
        foreach ($due as $payment) {
            $payments->verify($payment, 'job');
        }
        $this->info('Checked '.$due->count().' payment(s).');

        return self::SUCCESS;
    }
}
