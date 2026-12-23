<?php

namespace App\Console\Commands;

use App\Domains\NanoLibo\LoraVersions;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;

#[Signature('nano-libo:register-version {number : N of nano-libo-v{N}.safetensors, already uploaded to the private Hugging Face repo} {--steps=} {--rank=} {--note=}')]
#[Description('Record an uploaded Nano Libo LoRA as a candidate version (it is approved only after the blind test)')]
class NanoLiboRegisterVersion extends Command
{
    public function handle(LoraVersions $versions): int
    {
        $number = (int) $this->argument('number');
        $registered = $versions->register($number, [
            'steps' => $this->option('steps') !== null ? (int) $this->option('steps') : null,
            'rank' => $this->option('rank') !== null ? (int) $this->option('rank') : null,
            'note' => $this->option('note'),
        ]);
        if ($registered['id'] === null) {
            $this->error('Not recorded: '.$registered['error']);

            return self::FAILURE;
        }
        $this->info('nano-libo-v'.$number.' recorded as a candidate.');

        return self::SUCCESS;
    }
}
