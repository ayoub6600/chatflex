<?php

namespace App\Console\Commands;

use App\Domains\NanoLibo\Versions;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Storage;
use RuntimeException;

#[Signature('nano-libo:add-version {file : A trained .safetensors LoRA on this server} {--photos=0} {--steps=} {--rank=}')]
#[Description('Add a LoRA trained elsewhere as a candidate version; it draws for customers only after the blind choice')]
class AddNanoLiboVersion extends Command
{
    public function handle(Versions $versions): int
    {
        $file = (string) $this->argument('file');
        if (! is_file($file)) {
            $this->error('File not found.');

            return self::FAILURE;
        }
        $copy = 'nano-libo/runs/added.safetensors';
        Storage::disk('local')->put($copy, (string) file_get_contents($file));
        try {
            $version = $versions->add($copy, (int) $this->option('photos'), array_filter([
                'engine' => 'added', 'steps' => (int) $this->option('steps'), 'rank' => (int) $this->option('rank'),
            ]), 0);
        } catch (RuntimeException $e) {
            Storage::disk('local')->delete($copy);
            $this->error($e->getMessage());

            return self::FAILURE;
        }
        $this->info("nano-libo-v{$version->number} is a candidate. Compare it in the console.");

        return self::SUCCESS;
    }
}
