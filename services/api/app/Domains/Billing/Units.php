<?php

namespace App\Domains\Billing;

use Illuminate\Support\Facades\DB;
use RuntimeException;

/** Takes and returns message units from a user's subscriptions (soonest-ending first), with ledger rows. */
final class Units
{
    /**
     * Must run inside a transaction.
     *
     * @return array<int, int> units taken per subscription id
     *
     * @throws RuntimeException no_balance
     */
    public function take(int $userId, int $units, string $reason): array
    {
        $subscriptions = DB::table('subscriptions')->where('user_id', $userId)->where('ends_at', '>', now())
            ->where('units_remaining', '>', 0)->orderBy('ends_at')->orderBy('id')->lockForUpdate()->get(['id', 'units_remaining']);
        if ((int) $subscriptions->sum('units_remaining') < $units) {
            throw new RuntimeException('no_balance');
        }
        $taken = [];
        foreach ($subscriptions as $subscription) {
            if ($units === 0) {
                break;
            }
            $take = min($units, (int) $subscription->units_remaining);
            DB::table('subscriptions')->where('id', $subscription->id)->decrement('units_remaining', $take, ['updated_at' => now()]);
            DB::table('ledger_entries')->insert(['user_id' => $userId, 'subscription_id' => $subscription->id, 'kind' => 'consume',
                'units' => -$take, 'reason' => $reason, 'created_at' => now()]);
            $taken[$subscription->id] = $take;
            $units -= $take;
        }

        return $taken;
    }

    /** @param array<int, int> $taken what take() returned */
    public function refund(int $userId, array $taken, string $reason): void
    {
        DB::transaction(function () use ($userId, $taken, $reason) {
            foreach ($taken as $subscriptionId => $units) {
                DB::table('subscriptions')->where('id', $subscriptionId)->increment('units_remaining', $units, ['updated_at' => now()]);
                DB::table('ledger_entries')->insert(['user_id' => $userId, 'subscription_id' => $subscriptionId, 'kind' => 'refund',
                    'units' => $units, 'reason' => $reason, 'created_at' => now()]);
            }
        });
    }
}
