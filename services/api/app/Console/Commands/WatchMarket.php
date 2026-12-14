<?php

namespace App\Console\Commands;

use App\Domains\Market\MarketPrices;
use App\Domains\Market\PriceAlerts;
use Illuminate\Console\Command;

/** Keeps «سوق اليوم» fresh (gold every few minutes) and sends price alerts that were reached. */
class WatchMarket extends Command
{
    protected $signature = 'market:watch {--force : Fetch gold now}';

    protected $description = 'Refresh market prices and send reached price alerts';

    public function handle(MarketPrices $prices, PriceAlerts $alerts): int
    {
        if (! config('chatflex.market.enabled', true)) {
            return self::SUCCESS;
        }
        $fetched = $prices->refreshGold((bool) $this->option('force'));
        $fired = $alerts->check();
        $this->info('Market: gold '.($fetched ? 'updated' : 'kept').", {$fired} alerts sent.");

        return self::SUCCESS;
    }
}
