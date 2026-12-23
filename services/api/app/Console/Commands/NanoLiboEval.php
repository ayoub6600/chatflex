<?php

namespace App\Console\Commands;

use App\Domains\NanoLibo\BlindEval;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;

#[Signature('nano-libo:eval {--seconds=45 : How long one pass may draw}')]
#[Description('Draw the missing blind-test pairs of candidate Nano Libo versions the owner asked to test')]
class NanoLiboEval extends Command
{
    public function handle(BlindEval $eval): int
    {
        $prompts = count(BlindEval::prompts());
        $candidates = DB::table('nano_libo_versions')->where('status', 'candidate')->whereNotNull('eval_requested_at')->orderBy('number')->pluck('id');
        foreach ($candidates as $id) {
            if (DB::table('nano_libo_eval_pairs')->where('version_id', $id)->count() >= $prompts) {
                continue;
            }
            $this->line('Version '.$id.': '.$eval->drawMissing((int) $id, (float) $this->option('seconds')).' pairs drawn');
            break;
        }

        return self::SUCCESS;
    }
}
