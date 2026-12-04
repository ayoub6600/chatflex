<?php

namespace App\Console\Commands;

use App\Domains\Billing\LydTelegramFeed;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Schema;

#[Signature('rates:lyd')]
#[Description('Read the Libyan dollar rate from Telegram channels and reprice dollar-priced plans')]
class FetchLydRates extends Command
{
    public function handle(LydTelegramFeed $feed): int
    {
        if (! Schema::hasTable('pricing_settings') || ! config('chatflex.pricing.telegram_feed', true)) {
            return self::SUCCESS;
        }
        $result = $feed->run();
        $this->info("LYD feed: {$result['reason']} ({$result['readings']} readings)".(isset($result['rate']) ? " rate {$result['rate']}" : ''));

        return self::SUCCESS;
    }
}
