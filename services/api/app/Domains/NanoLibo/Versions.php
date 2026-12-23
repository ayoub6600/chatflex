<?php

namespace App\Domains\NanoLibo;

use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;
use RuntimeException;
use stdClass;
use Throwable;

/** The trained versions: a new one waits as a candidate until the owner picks its pictures without knowing which is which. */
final class Versions
{
    public const FOLDER = 'nano-libo/loras';

    public const EVAL = 'nano-libo/eval';

    public static function current(): ?stdClass
    {
        $version = DB::table('nano_libo_versions')->where('status', 'approved')->orderByDesc('number')->first();

        return $version !== null && Storage::disk('local')->exists($version->file) ? $version : null;
    }

    /**
     * A signed address of the file for fal and our own GPU, which cannot read a private Hugging Face
     * repo. It stays the same for days, so they download the file once and not for every picture.
     */
    public static function url(stdClass $version): string
    {
        return Cache::remember('nano-libo-lora-url:'.$version->id, now()->addDays(5), fn () => url(URL::temporarySignedRoute(
            'nano-libo.lora', now()->addDays(7), ['name' => 'nano-libo-v'.$version->number], absolute: false)));
    }

    /**
     * Saves a trained file as the next candidate. It is kept here first, so a Hugging Face problem never loses it.
     *
     * @param  array<string, mixed>  $settings
     */
    public function add(string $path, int $photos, array $settings, int $pairs): stdClass
    {
        $disk = Storage::disk('local');
        if (! self::looksLikeLora($disk->path($path))) {
            throw new RuntimeException('The trained file is damaged.');
        }
        $number = (int) DB::table('nano_libo_versions')->max('number') + 1;
        $file = self::FOLDER.'/nano-libo-v'.$number.'.safetensors';
        $disk->delete($file);
        $disk->move($path, $file);
        $id = DB::table('nano_libo_versions')->insertGetId([
            'number' => $number, 'file' => $file, 'photos' => $photos, 'status' => 'candidate', 'settings' => json_encode($settings),
            'eval_new_side' => random_int(0, 1) === 1 ? 'a' : 'b', 'eval_pairs' => $pairs, 'created_at' => now(), 'updated_at' => now(),
        ]);
        $version = DB::table('nano_libo_versions')->find($id);
        $this->toHuggingFace($version);

        return $version;
    }

    /** Versions that could not be uploaded when they were made. */
    public function retryUploads(): void
    {
        if (! HuggingFace::ready()) {
            return;
        }
        foreach (DB::table('nano_libo_versions')->whereNull('hf_path')->orderBy('id')->limit(2)->get() as $version) {
            if (Cache::add('nano-libo-hf-retry:'.$version->id, 1, now()->addHours(6))) {
                $this->toHuggingFace($version);
            }
        }
    }

    private function toHuggingFace(stdClass $version): void
    {
        if (! HuggingFace::ready() || ! Storage::disk('local')->exists($version->file)) {
            return;
        }
        $name = basename($version->file);
        try {
            app(HuggingFace::class)->upload(Storage::disk('local')->path($version->file), $name, self::card());
            DB::table('nano_libo_versions')->where('id', $version->id)->update(['hf_path' => HuggingFace::repo().'/'.$name, 'updated_at' => now()]);
        } catch (Throwable $e) {
            Log::warning('Nano Libo: upload to Hugging Face failed: '.Secrets::clean($e->getMessage()));
        }
    }

    /** The model card: counts, dates and settings, and nothing about any customer. */
    public static function card(): string
    {
        $rows = DB::table('nano_libo_versions')->orderByDesc('number')->get()->map(function (stdClass $v): string {
            $s = (array) json_decode((string) $v->settings, true);

            return sprintf('| nano-libo-v%d.safetensors | %s | %d | %s steps, rank %s, lr %s, %s px, %s |', $v->number, substr((string) $v->created_at, 0, 10),
                $v->photos, $s['steps'] ?? '?', $s['rank'] ?? '?', $s['learning_rate'] ?? '?', $s['resolution'] ?? '?', $s['engine'] ?? '?');
        })->implode("\n");

        return <<<CARD
        ---
        license: apache-2.0
        base_model: black-forest-labs/FLUX.2-klein-base-4B
        tags: [lora, flux2, text-to-image]
        ---
        # نانو ليبو (Nano Libo)

        LoRA for Libyan food, places, clothes and ads. Trained on FLUX.2 klein base 4B; load it on `FLUX.2-klein-4B` (4 steps).

        | File | Date | Pictures | Settings |
        |---|---|---|---|
        {$rows}

        هذه الصفحة بدون أي بيانات زباين: لا أسماء، لا أرقام، ولا صور. الصور المستعملة في التدريب وافق عليها صاحبها ثم صاحب ChatFlex.
        CARD;
    }

    /**
     * The owner's blind choice: the side ('a' or 'b') whose pictures are better, or 'none'.
     *
     * @return array{new_side: string, approved: bool}
     */
    public function choose(int $id, string $side): array
    {
        return DB::transaction(function () use ($id, $side): array {
            $version = DB::table('nano_libo_versions')->lockForUpdate()->find($id);
            if ($version === null || $version->status !== 'candidate' || (int) $version->eval_pairs < 1) {
                throw new RuntimeException('This version is not waiting for a choice.');
            }
            $approved = $side === $version->eval_new_side;
            if ($approved) {
                DB::table('nano_libo_versions')->where('status', 'approved')->update(['status' => 'retired', 'updated_at' => now()]);
            }
            DB::table('nano_libo_versions')->where('id', $id)->update(['status' => $approved ? 'approved' : 'retired', 'chosen_at' => now(), 'updated_at' => now()]);

            return ['new_side' => (string) $version->eval_new_side, 'approved' => $approved];
        });
    }

    /** One comparison picture on disk. The side does not tell which version drew it. */
    public static function picture(stdClass $version, int $pair, string $side): string
    {
        return self::EVAL.'/v'.$version->number.'/'.($side === $version->eval_new_side ? 'new' : 'old').'/'.sprintf('%02d', $pair).'.jpg';
    }

    /** @return list<string> */
    public static function prompts(): array
    {
        $lines = @file(config('chatflex.nano_libo.files').'/eval_prompts.txt', FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: [];

        return array_values(array_filter(array_map('trim', $lines), fn ($line) => $line !== '' && ! str_starts_with($line, '#')));
    }

    /** A safetensors file starts with the length of a JSON header that names LoRA weights. */
    public static function looksLikeLora(string $file): bool
    {
        $handle = @fopen($file, 'rb');
        if ($handle === false) {
            return false;
        }
        $length = unpack('P', str_pad((string) fread($handle, 8), 8, "\0"))[1];
        $header = $length > 2 && $length < 20_000_000 ? (string) stream_get_contents($handle, $length) : '';
        fclose($handle);

        return is_array(json_decode($header, true)) && stripos($header, 'lora') !== false;
    }
}
