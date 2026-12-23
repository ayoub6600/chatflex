<?php

namespace App\Console\Commands;

use App\Domains\NanoLibo\Trainer;
use DomainException;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;

/** The scheduler runs this every few minutes: it moves the active training one step, or starts one when it is due. */
#[Signature('nano-libo:train {--now : Start without waiting for new pictures or days (free, on Kaggle)}')]
#[Description('Start or continue training Nano Libo on the approved pictures')]
class TrainNanoLibo extends Command
{
    public function handle(Trainer $trainer): int
    {
        if ($this->option('now')) {
            try {
                $trainer->request('kaggle');
            } catch (DomainException $e) {
                $this->error($e->getMessage());

                return self::FAILURE;
            }
        }
        $run = $trainer->tick();
        if ($run === null) {
            $this->line('Nothing to train now ('.(Trainer::waitingFor() ?? 'busy').').');

            return self::SUCCESS;
        }
        $this->line("Run {$run->id} ({$run->engine}): {$run->status}".($run->error === null ? '' : ' - '.$run->error));

        return $run->status === 'failed' ? self::FAILURE : self::SUCCESS;
    }
}
