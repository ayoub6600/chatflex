<?php

namespace App\Console\Commands;

use App\Domains\NanoLibo\LoraTrainer;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;

#[Signature('nano-libo:train {--force : Train now, without waiting for 200 new pictures and 14 days}')]
#[Description('Queue a Nano Libo LoRA training run when enough new approved pictures came in')]
class NanoLiboTrain extends Command
{
    public function handle(LoraTrainer $trainer): int
    {
        $started = $trainer->start((bool) $this->option('force'));
        if ($started['run'] === null) {
            $this->line('No run: '.$started['reason']);

            return self::SUCCESS;
        }
        $this->info("Run {$started['run']} queued with {$started['samples']} pictures.");
        $this->line($started['started_on_kaggle'] ? 'The Kaggle notebook was started.' : 'Open the Kaggle notebook and press «Save & Run All» (or set the Kaggle keys so the server starts it).');

        return self::SUCCESS;
    }
}
