<?php

namespace App\Domains\NanoLibo;

use DomainException;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;
use RuntimeException;
use stdClass;
use Throwable;
use ZipArchive;

/**
 * Takes one training run from the approved pictures to a candidate version, one step at a time.
 *
 * tick() runs from the scheduler. Kaggle: queued → uploading → training → done. fal (paid, only by the
 * owner's button): queued → training → evaluating → done. Any step may end in failed.
 */
final class Trainer
{
    /** Below this there is nothing to learn from, even when the owner asks. */
    public const FLOOR = 20;

    private const ACTIVE = ['queued', 'uploading', 'training', 'evaluating'];

    private const KAGGLE_HOURS = 14;

    private const FAL_HOURS = 6;

    /** fal draws this many comparison pairs per tick. */
    private const PAIRS_PER_TICK = 10;

    public function __construct(private readonly Kaggle $kaggle, private readonly Fal $fal, private readonly Versions $versions, private readonly Dataset $dataset) {}

    public static function active(): ?stdClass
    {
        return DB::table('nano_libo_runs')->whereIn('status', self::ACTIVE)->orderBy('id')->first();
    }

    public static function newPhotos(): int
    {
        return Dataset::usable()->whereNull('s.trained_run_id')->count();
    }

    public static function approvedPhotos(): int
    {
        return Dataset::usable()->count();
    }

    /** Asks for a run; the scheduler does the work. The message of a DomainException is shown to the owner. */
    public function request(string $engine): int
    {
        if ($engine === 'fal' && ! Fal::trainingAllowed()) {
            throw new DomainException('التدريب المدفوع على fal مطفي. يتفعّل بـ CHATFLEX_NANO_LIBO_TRAIN_FAL=true ومفتاح fal.');
        }
        if ($engine === 'kaggle' && ! Kaggle::ready()) {
            throw new DomainException('Kaggle مش مربوط توا. حط CHATFLEX_KAGGLE_USERNAME و CHATFLEX_KAGGLE_KEY في السيرفر.');
        }
        if (self::approvedPhotos() < self::FLOOR) {
            throw new DomainException('لازم '.self::FLOOR.' صورة موافق عليها على الأقل.');
        }

        return Cache::lock('nano-libo-request', 10)->block(5, function () use ($engine): int {
            if (self::active() !== null) {
                throw new DomainException('فيه تدريب شغّال توا، استنى لين يكمل.');
            }

            return DB::table('nano_libo_runs')->insertGetId([
                'engine' => $engine, 'cost_usd' => $engine === 'fal' ? Fal::trainingCost() : 0, 'state' => '{}', 'created_at' => now(), 'updated_at' => now(),
            ]);
        });
    }

    /** Draws the comparison pictures through fal for a version that has none; paid, so only the owner's button asks for it. */
    public function compare(int $versionId): int
    {
        if (! Fal::ready()) {
            throw new DomainException('المقارنة هذي ترسم بـ fal، وما فيش مفتاح fal في السيرفر.');
        }

        return Cache::lock('nano-libo-request', 10)->block(5, function () use ($versionId): int {
            $version = DB::table('nano_libo_versions')->find($versionId);
            if ($version === null || $version->status !== 'candidate' || (int) $version->eval_pairs > 0) {
                throw new DomainException('النسخة هذي ما تحتاجش صور مقارنة.');
            }
            if (self::active() !== null) {
                throw new DomainException('فيه تدريب شغّال توا، استنى لين يكمل.');
            }

            return DB::table('nano_libo_runs')->insertGetId([
                'engine' => 'fal', 'status' => 'evaluating', 'photos' => $version->photos, 'version_id' => $version->id, 'cost_usd' => Fal::comparisonCost(),
                'state' => json_encode(['ids' => [], 'since' => now()->timestamp, 'drawn' => 0]), 'created_at' => now(), 'updated_at' => now(),
            ]);
        });
    }

    /** Why no run starts by itself now, or null when one is due. */
    public static function waitingFor(): ?string
    {
        $minimum = max(self::FLOOR, (int) config('chatflex.nano_libo.train_min_new'));
        $new = self::newPhotos();
        $done = DB::table('nano_libo_runs')->where('status', 'done')->max('created_at');
        $last = DB::table('nano_libo_runs')->max('created_at');
        $recent = DB::table('nano_libo_runs')->orderByDesc('id')->limit(3)->pluck('status');

        return match (true) {
            ! Kaggle::ready() => 'kaggle',
            $new < $minimum => 'photos',
            $done !== null && Carbon::parse($done)->addDays((int) config('chatflex.nano_libo.train_every_days'))->isFuture() => 'days',
            $last !== null && Carbon::parse($last)->addDay()->isFuture() => 'days',
            // Something is wrong with the setup: stop trying until the owner presses the button.
            $recent->count() === 3 && $recent->every(fn ($status) => $status === 'failed') => 'failures',
            default => null,
        };
    }

    /** One step of the active run, or a new run when one is due. Returns the run it worked on. */
    public function tick(bool $mayStart = true): ?stdClass
    {
        $lock = Cache::lock('nano-libo-train', 3600);
        if (! $lock->get()) {
            return null;
        }
        try {
            $this->versions->retryUploads();
            $run = self::active();
            if ($run === null && $mayStart && self::waitingFor() === null) {
                $run = DB::table('nano_libo_runs')->find($this->request('kaggle'));
            }
            if ($run === null) {
                return null;
            }
            $this->step($run);

            return DB::table('nano_libo_runs')->find($run->id);
        } finally {
            $lock->release();
        }
    }

    private function step(stdClass $run): void
    {
        $state = (array) json_decode((string) $run->state, true);
        try {
            match ($run->engine.':'.$run->status) {
                'kaggle:queued' => $this->upload($run, $state),
                'kaggle:uploading' => $this->startNotebook($run, $state),
                'kaggle:training' => $this->collectFromKaggle($run, $state),
                'fal:queued' => $this->startFal($run, $state),
                'fal:training' => $this->collectFromFal($run, $state),
                'fal:evaluating' => $this->drawPairs($run, $state),
                default => throw new RuntimeException('Unknown step.'),
            };
            if (($state['tries'] ?? 0) > 0) {
                // It answered again: only failures in a row count.
                $this->forgetTries($run);
            }
        } catch (Throwable $e) {
            $message = Secrets::clean($e->getMessage());
            Log::warning('Nano Libo training, '.$run->status.': '.$message);
            $tries = (int) ($state['tries'] ?? 0) + 1;
            // A paid start is never repeated by itself: fal may have accepted the first one.
            if ($e instanceof DomainException || $tries >= 3 || ($run->engine === 'fal' && $run->status === 'queued')) {
                $this->fail($run, $message);

                return;
            }
            $this->update($run, ['state' => ['tries' => $tries] + $state, 'error' => $message]);
        }
    }

    /** @param  array<string, mixed>  $state */
    private function upload(stdClass $run, array $state): void
    {
        $files = rtrim((string) config('chatflex.nano_libo.files'), '/');
        $extra = ['train.py' => $files.'/train/train.py', 'requirements.txt' => $files.'/train/requirements.txt', 'eval_prompts.txt' => $files.'/eval_prompts.txt'];
        $current = Versions::current();
        if ($current !== null) {
            $extra['current.safetensors'] = Storage::disk('local')->path($current->file);
        }
        $export = $this->dataset->export($extra);
        try {
            $this->enough($export['count']);
            $this->kaggle->uploadDataset($export['path']);
        } finally {
            Storage::disk('local')->delete($export['path']);
        }
        $this->update($run, ['status' => 'uploading', 'photos' => $export['count'], 'error' => null, 'state' => ['ids' => $export['ids'], 'since' => now()->timestamp]]);
    }

    /** @param  array<string, mixed>  $state */
    private function startNotebook(stdClass $run, array $state): void
    {
        $status = $this->kaggle->datasetStatus();
        if (in_array($status, ['FAILED', 'ERROR', 'DELETED'], true)) {
            throw new DomainException('Kaggle could not prepare the pictures.');
        }
        if ($status !== 'READY') {
            $this->expire($state, 3);

            return;
        }
        $this->kaggle->startNotebook((string) file_get_contents(config('chatflex.nano_libo.files').'/train/kaggle_train.ipynb'));
        $this->update($run, ['status' => 'training', 'error' => null, 'state' => ['ids' => $state['ids'], 'since' => now()->timestamp]]);
    }

    /** @param  array<string, mixed>  $state */
    private function collectFromKaggle(stdClass $run, array $state): void
    {
        $now = $this->kaggle->notebookStatus();
        if (in_array($now['status'], ['ERROR', 'CANCEL_ACKNOWLEDGED', 'CANCEL_REQUESTED'], true)) {
            throw new DomainException('Kaggle stopped the training. '.$now['message']);
        }
        if ($now['status'] !== 'COMPLETE') {
            $this->expire($state, self::KAGGLE_HOURS);

            return;
        }
        $disk = Storage::disk('local');
        $folder = 'nano-libo/runs/'.$run->id;
        $found = $this->kaggle->download(['nano-libo.safetensors', 'eval.zip', 'result.json'], $folder);
        if (! in_array('nano-libo.safetensors', $found, true)) {
            throw new RuntimeException('Kaggle finished without a trained file.');
        }
        $result = in_array('result.json', $found, true) ? (array) json_decode((string) $disk->get($folder.'/result.json'), true) : [];
        $number = (int) DB::table('nano_libo_versions')->max('number') + 1;
        $pairs = in_array('eval.zip', $found, true) ? $this->unpackPairs($disk->path($folder.'/eval.zip'), $number) : 0;
        $settings = ['engine' => 'kaggle'] + array_intersect_key($result, array_flip(['steps', 'rank', 'learning_rate', 'resolution', 'base', 'minutes']));
        $version = $this->versions->add($folder.'/nano-libo.safetensors', (int) ($result['pictures'] ?? $run->photos), $settings, $pairs);
        $disk->deleteDirectory($folder);
        $this->finish($run, $state, $version);
        $this->clearKaggle();
    }

    /** @param  array<string, mixed>  $state */
    private function startFal(stdClass $run, array $state): void
    {
        if (! Fal::trainingAllowed()) {
            throw new DomainException('Paid training on fal is off.');
        }
        $export = $this->dataset->export([], heic: false);
        try {
            $this->enough($export['count']);
            $id = $this->fal->startTraining(self::datasetUrl($export['path']));
        } catch (Throwable $e) {
            Storage::disk('local')->delete($export['path']);
            throw $e;
        }
        $this->update($run, ['status' => 'training', 'photos' => $export['count'], 'error' => null,
            'state' => ['ids' => $export['ids'], 'since' => now()->timestamp, 'request' => $id, 'zip' => $export['path']]]);
    }

    /** @param  array<string, mixed>  $state */
    private function collectFromFal(stdClass $run, array $state): void
    {
        $url = $this->fal->trained((string) $state['request']);
        if ($url === null) {
            $this->expire($state, self::FAL_HOURS);

            return;
        }
        $disk = Storage::disk('local');
        $folder = 'nano-libo/runs/'.$run->id;
        $disk->makeDirectory($folder);
        $got = Http::connectTimeout(15)->timeout(900)->sink($disk->path($folder.'/nano-libo.safetensors'))->get($url);
        if (! $got->successful()) {
            throw new RuntimeException('fal did not give the trained file (HTTP '.$got->status().').');
        }
        // The pairs are drawn next; until then the version cannot be compared or chosen.
        $version = $this->versions->add($folder.'/nano-libo.safetensors', (int) $run->photos,
            ['engine' => 'fal', 'steps' => Fal::STEPS, 'learning_rate' => 0.00005], 0);
        $disk->deleteDirectory($folder);
        $disk->delete((string) ($state['zip'] ?? ''));
        $this->update($run, ['status' => 'evaluating', 'version_id' => $version->id, 'error' => null, 'state' => ['ids' => $state['ids'], 'since' => now()->timestamp, 'drawn' => 0]]);
    }

    /** @param  array<string, mixed>  $state */
    private function drawPairs(stdClass $run, array $state): void
    {
        $version = DB::table('nano_libo_versions')->find($run->version_id);
        $old = Versions::current();
        $prompts = Versions::prompts();
        $disk = Storage::disk('local');
        $drawn = (int) $state['drawn'];
        $end = min(count($prompts), $drawn + self::PAIRS_PER_TICK);
        for ($pair = $drawn; $pair < $end; $pair++) {
            foreach (['new' => $version, 'old' => $old] as $which => $lora) {
                $path = Versions::EVAL.'/v'.$version->number.'/'.$which.'/'.sprintf('%02d', $pair).'.jpg';
                if ($disk->exists($path)) {
                    continue;
                }
                $bytes = $this->fal->draw($prompts[$pair], 1000 + $pair, [768, 768], $lora === null ? null : Versions::url($lora));
                if ($bytes === null) {
                    throw new RuntimeException('fal did not draw a comparison picture.');
                }
                $disk->put($path, $bytes);
                DB::table('image_draws')->insert(['provider' => 'nano_libo_eval', 'cost_usd' => Fal::cost([768, 768]), 'created_at' => now()]);
            }
        }
        if ($end < count($prompts)) {
            $this->update($run, ['error' => null, 'state' => ['drawn' => $end] + $state]);

            return;
        }
        DB::table('nano_libo_versions')->where('id', $version->id)->update(['eval_pairs' => count($prompts), 'updated_at' => now()]);
        $this->finish($run, $state, $version);
    }

    /** @param  array<string, mixed>  $state */
    private function finish(stdClass $run, array $state, stdClass $version): void
    {
        foreach (array_chunk((array) ($state['ids'] ?? []), 500) as $ids) {
            DB::table('nano_libo_samples')->whereIn('id', $ids)->whereNull('trained_run_id')->update(['trained_run_id' => $run->id]);
        }
        $this->update($run, ['status' => 'done', 'version_id' => $version->id, 'error' => null, 'state' => [], 'finished_at' => now()]);
    }

    private function fail(stdClass $run, string $message): void
    {
        $state = (array) json_decode((string) $run->state, true);
        if (isset($state['zip'])) {
            Storage::disk('local')->delete($state['zip']);
        }
        Storage::disk('local')->deleteDirectory('nano-libo/runs/'.$run->id);
        if ($run->engine === 'kaggle' && $run->status !== 'queued') {
            $this->clearKaggle();
        }
        $this->update($run, ['status' => 'failed', 'error' => $message, 'state' => [], 'finished_at' => now()]);
    }

    private function forgetTries(stdClass $run): void
    {
        $state = (array) json_decode((string) DB::table('nano_libo_runs')->where('id', $run->id)->value('state'), true);
        if (isset($state['tries'])) {
            unset($state['tries']);
            $this->update($run, ['state' => $state, 'error' => null]);
        }
    }

    /** @param  array<string, mixed>  $values */
    private function update(stdClass $run, array $values): void
    {
        if (isset($values['state'])) {
            $values['state'] = json_encode((object) $values['state']);
        }
        DB::table('nano_libo_runs')->where('id', $run->id)->update($values + ['updated_at' => now()]);
    }

    /** @param  array<string, mixed>  $state */
    private function expire(array $state, int $hours): void
    {
        if (now()->timestamp - (int) ($state['since'] ?? now()->timestamp) > $hours * 3600) {
            throw new DomainException('It took more than '.$hours.' hours, so it was stopped.');
        }
    }

    private function enough(int $count): void
    {
        if ($count < self::FLOOR) {
            throw new DomainException('Only '.$count.' usable pictures; at least '.self::FLOOR.' are needed.');
        }
    }

    /** Takes only our own picture names out of the archive, and counts the complete pairs. */
    private function unpackPairs(string $file, int $number): int
    {
        $zip = new ZipArchive;
        if ($zip->open($file) !== true) {
            return 0;
        }
        $disk = Storage::disk('local');
        $folder = Versions::EVAL.'/v'.$number;
        $disk->deleteDirectory($folder);
        $pairs = 0;
        for ($pair = 0; $pair < count(Versions::prompts()); $pair++) {
            $names = array_map(fn ($side) => $side.'/'.sprintf('%02d', $pair).'.jpg', ['new', 'old']);
            $pictures = array_filter(array_map(fn ($name) => $zip->getFromName($name), $names));
            if (count($pictures) !== 2) {
                break;
            }
            foreach ($pictures as $i => $bytes) {
                $disk->put($folder.'/'.$names[$i], $bytes);
            }
            $pairs++;
        }
        $zip->close();

        return $pairs;
    }

    /** Leaves no pictures on Kaggle between trainings: the private dataset becomes one small text file. */
    private function clearKaggle(): void
    {
        $path = Dataset::FOLDER.'/empty.zip';
        Storage::disk('local')->makeDirectory(Dataset::FOLDER);
        $zip = new ZipArchive;
        try {
            $zip->open(Storage::disk('local')->path($path), ZipArchive::CREATE | ZipArchive::OVERWRITE);
            $zip->addFromString('empty.txt', 'The pictures are removed after every training.');
            $zip->close();
            $this->kaggle->uploadDataset($path);
        } catch (Throwable $e) {
            Log::warning('Nano Libo: the Kaggle dataset was not emptied: '.Secrets::clean($e->getMessage()));
        } finally {
            Storage::disk('local')->delete($path);
        }
    }

    private static function datasetUrl(string $path): string
    {
        return url(URL::temporarySignedRoute('nano-libo.dataset', now()->addHours(self::FAL_HOURS), ['name' => basename($path, '.zip')], absolute: false));
    }
}
