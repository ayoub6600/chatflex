<?php

namespace App\Console\Commands;

use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

#[Signature('chatflex:speech-prune')]
#[Description('Remove expired encrypted speech audio while preserving replay protection')]
class PruneSpeechAudio extends Command
{
    public function handle(): int
    {
        if (! Schema::hasTable('speech_renders')) {
            return self::SUCCESS;
        }
        $count = DB::table('speech_renders')->where('expires_at', '<=', now())->whereNotNull('audio_ciphertext')
            ->update(['audio_ciphertext' => null]);
        $this->info('Expired speech audio cleared: '.$count);

        return self::SUCCESS;
    }
}
