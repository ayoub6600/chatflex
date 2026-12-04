<?php

namespace App\Console\Commands;

use App\Services\Payment\LypayTopUpService;
use Illuminate\Console\Command;

/** A LYPay top-up nobody opened for 15 minutes alerts the admins once more (once per request). */
class RemindLypayTopups extends Command
{
    protected $signature = 'topups:lypay-remind';

    protected $description = 'Alert the admins again about LYPay top-up requests still unopened after 15 minutes';

    public function handle(LypayTopUpService $topups): int
    {
        $n = $topups->remind();
        if ($n) {
            $this->info("reminded $n");
        }

        return self::SUCCESS;
    }
}
