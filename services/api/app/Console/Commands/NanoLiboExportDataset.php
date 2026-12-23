<?php

namespace App\Console\Commands;

use App\Domains\NanoLibo\DatasetExport;
use App\Domains\NanoLibo\LoraTrainer;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Storage;

#[Signature('nano-libo:export-dataset {--out= : Output folder (default storage/app/nano-libo/exports/<date>)} {--all : Every approved picture, not only the ones no version was trained on yet}')]
#[Description('Export the approved Nano Libo training pictures as dataset.zip + manifest.json (duplicates removed)')]
class NanoLiboExportDataset extends Command
{
    public function handle(DatasetExport $export): int
    {
        $out = (string) ($this->option('out') ?: Storage::disk('local')->path(LoraTrainer::FOLDER.now('UTC')->format('Ymd_His')));
        $built = $export->build($out, (bool) $this->option('all'));
        $this->info("{$built['count']} pictures ({$built['skipped']} duplicates or missing files skipped)");
        $this->line($built['zip']);
        $this->line($built['manifest']);

        return self::SUCCESS;
    }
}
