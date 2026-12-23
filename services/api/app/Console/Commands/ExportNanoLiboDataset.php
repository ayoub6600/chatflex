<?php

namespace App\Console\Commands;

use App\Domains\NanoLibo\Dataset;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Storage;

#[Signature('nano-libo:export-dataset')]
#[Description('Pack the approved Nano Libo pictures and captions into one zip')]
class ExportNanoLiboDataset extends Command
{
    public function handle(Dataset $dataset): int
    {
        $export = $dataset->export();
        $this->info($export['count'].' pictures: '.Storage::disk('local')->path($export['path']));
        $this->line('Skipped: '.json_encode($export['manifest']['skipped']));
        $this->warn('It holds customers\' pictures: delete it when you are done.');

        return self::SUCCESS;
    }
}
