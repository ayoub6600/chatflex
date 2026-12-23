<?php

namespace App\Domains\NanoLibo;

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/**
 * The blind test of a candidate LoRA: the same 50 fixed prompts, drawn with the same seed by the
 * approved version (or the plain model when there is none yet) and by the candidate. The console
 * shows each pair as «left / right» in a random order and never says which is which.
 */
final class BlindEval
{
    public const FOLDER = 'nano-libo/evals/';

    private const SEED = 20261223;

    public function __construct(private readonly FalLora $fal, private readonly LoraVersions $versions) {}

    /** @return list<string> */
    public static function prompts(): array
    {
        $lines = preg_split('/\R/u', (string) @file_get_contents(resource_path('nano_libo/eval_prompts.txt'))) ?: [];

        return array_values(array_filter(array_map('trim', $lines), fn (string $line) => $line !== '' && ! str_starts_with($line, '#')));
    }

    /**
     * Draws the pairs that are still missing, for at most $seconds. Returns how many were drawn.
     */
    public function drawMissing(int $versionId, float $seconds = 45): int
    {
        $version = DB::table('nano_libo_versions')->where('id', $versionId)->where('status', 'candidate')->first();
        if ($version === null || ! $this->fal->configured()) {
            return 0;
        }
        $new = $this->fal->servingUrl($version);
        $approved = $this->versions->approved();
        $old = $approved === null ? null : $this->fal->servingUrl($approved);
        if ($new === null || ($approved !== null && $old === null)) {
            return 0;
        }
        $done = DB::table('nano_libo_eval_pairs')->where('version_id', $versionId)->pluck('prompt_index')->all();
        $started = microtime(true);
        $drawn = 0;
        foreach (self::prompts() as $index => $prompt) {
            if (in_array($index, $done, true)) {
                continue;
            }
            if (microtime(true) - $started > $seconds) {
                break;
            }
            $seed = self::SEED + $index;
            $before = $this->fal->render($prompt, $seed, [1024, 1024], $old);
            $after = $before === null ? null : $this->fal->render($prompt, $seed, [1024, 1024], $new);
            if ($before === null || $after === null) {
                // fal is down or out of today's money: the next run carries on from here.
                break;
            }
            $folder = self::FOLDER.$versionId.'/';
            $paths = [$folder.Str::lower(Str::random(24)).'.'.$before['extension'], $folder.Str::lower(Str::random(24)).'.'.$after['extension']];
            Storage::disk('local')->put($paths[0], $before['bytes']);
            Storage::disk('local')->put($paths[1], $after['bytes']);
            // The test's own spend shows on the console's spend card, apart from customers' pictures.
            DB::table('image_draws')->insert(array_fill(0, 2, ['user_id' => null, 'provider' => 'nano_libo_eval', 'cost_usd' => $this->fal->cost([1024, 1024]), 'created_at' => now()]));
            DB::table('nano_libo_eval_pairs')->insert([
                'version_id' => $versionId, 'prompt_index' => $index, 'old_path' => $paths[0], 'new_path' => $paths[1],
                'new_on_left' => random_int(0, 1) === 1, 'created_at' => now(), 'updated_at' => now(),
            ]);
            $drawn++;
        }

        return $drawn;
    }

    /**
     * The pairs as the owner sees them: no word about which side is the new version.
     *
     * @return list<array{id: int, prompt: string, picked: string|null}>
     */
    public function pairs(int $versionId): array
    {
        $prompts = self::prompts();

        return DB::table('nano_libo_eval_pairs')->where('version_id', $versionId)->orderBy('prompt_index')->get()
            ->map(fn ($pair) => [
                'id' => (int) $pair->id,
                'prompt' => $prompts[(int) $pair->prompt_index] ?? '',
                'picked' => match ($pair->choice) {
                    null => null,
                    'tie' => 'tie',
                    default => ($pair->choice === 'new') === (bool) $pair->new_on_left ? 'left' : 'right',
                },
            ])->all();
    }

    /** @param  'left'|'right'|'tie'  $side */
    public function vote(int $pairId, string $side): bool
    {
        $pair = DB::table('nano_libo_eval_pairs')->where('id', $pairId)->first();
        if ($pair === null || DB::table('nano_libo_versions')->where('id', $pair->version_id)->value('status') !== 'candidate') {
            return false;
        }
        $choice = $side === 'tie' ? 'tie' : ((($side === 'left') === (bool) $pair->new_on_left) ? 'new' : 'old');

        return DB::table('nano_libo_eval_pairs')->where('id', $pairId)->update(['choice' => $choice, 'updated_at' => now()]) === 1;
    }

    /** The stored file of one side of a pair. */
    public function picture(int $pairId, string $side): ?string
    {
        $pair = DB::table('nano_libo_eval_pairs')->where('id', $pairId)->first();
        if ($pair === null || ! in_array($side, ['left', 'right'], true)) {
            return null;
        }

        return (($side === 'left') === (bool) $pair->new_on_left) ? $pair->new_path : $pair->old_path;
    }

    /** @return array{prompts: int, drawn: int, total: int, voted: int, new: int, old: int, tie: int} */
    public function summary(int $versionId): array
    {
        $choices = DB::table('nano_libo_eval_pairs')->where('version_id', $versionId)->pluck('choice');

        return [
            'prompts' => count(self::prompts()),
            'drawn' => $choices->count(),
            'total' => $choices->count(),
            'voted' => $choices->filter()->count(),
            'new' => $choices->filter(fn ($choice) => $choice === 'new')->count(),
            'old' => $choices->filter(fn ($choice) => $choice === 'old')->count(),
            'tie' => $choices->filter(fn ($choice) => $choice === 'tie')->count(),
        ];
    }
}
