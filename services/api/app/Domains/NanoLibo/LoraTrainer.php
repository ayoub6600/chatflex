<?php

namespace App\Domains\NanoLibo;

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Throwable;

/**
 * Starts and follows a LoRA training run.
 *
 * A run is due when enough new approved pictures came in (200) and enough days passed since the
 * last version (14), or when the owner presses «درّب توا». The server builds the dataset and waits:
 * the free Kaggle notebook (tools/nano_libo) asks for its job, downloads the dataset, continues
 * from the last approved LoRA, uploads nano-libo-v{N} to the private Hugging Face repo and reports
 * back. With Kaggle keys set, the server also starts the notebook itself.
 */
final class LoraTrainer
{
    public const FOLDER = 'nano-libo/exports/';

    public function __construct(private readonly DatasetExport $export, private readonly LoraVersions $versions) {}

    /** @return array{new_samples: int, min_new_samples: int, days_since_last: int|null, min_days: int, due: bool, running: bool} */
    public function due(): array
    {
        $new = DB::table('nano_libo_samples')->where('status', 'approved')->whereNull('version_id')->count();
        $last = collect([
            DB::table('nano_libo_versions')->max('created_at'),
            DB::table('nano_libo_train_runs')->whereIn('status', ['done', 'failed'])->max('finished_at'),
        ])->filter()->max();
        $days = $last === null ? null : (int) floor(now()->parse($last)->diffInDays(now()));
        $minimum = (int) config('chatflex.images.nano_libo.training.min_new_samples', 200);
        $minDays = (int) config('chatflex.images.nano_libo.training.min_days', 14);
        $running = $this->current() !== null;

        return [
            'new_samples' => $new, 'min_new_samples' => $minimum, 'days_since_last' => $days, 'min_days' => $minDays,
            'due' => ! $running && $new >= $minimum && ($days === null || $days >= $minDays), 'running' => $running,
        ];
    }

    /** The run that is waiting for, or being worked on by, the trainer. A run silent for two days is given up. */
    public function current(): ?object
    {
        DB::table('nano_libo_train_runs')->whereIn('status', ['queued', 'running'])->where('updated_at', '<', now()->subDays(2))
            ->update(['status' => 'failed', 'error' => 'No word from the trainer for two days', 'finished_at' => now(), 'updated_at' => now()]);

        return DB::table('nano_libo_train_runs')->whereIn('status', ['queued', 'running'])->orderByDesc('id')->first();
    }

    /**
     * @param  bool  $force  «درّب توا»: skip the 200 pictures / 14 days rule (one approved picture is still needed)
     * @return array{run: int|null, reason: string, samples: int, started_on_kaggle: bool}
     */
    public function start(bool $force = false): array
    {
        $none = fn (string $reason) => ['run' => null, 'reason' => $reason, 'samples' => 0, 'started_on_kaggle' => false];
        if (LoraVersions::repo() === '' || trim((string) config('chatflex.images.nano_libo.training.token', '')) === '') {
            return $none('not_set_up');
        }
        if (config('chatflex.images.nano_libo.training.fal_trainer')) {
            // fal withdrew its FLUX.2 klein 4B trainer (its 9B one makes LoRAs the 4B model cannot load).
            return $none('fal_trainer_unavailable');
        }
        $due = $this->due();
        if ($due['running']) {
            return $none('already_running');
        }
        if (! $force && ! $due['due']) {
            return $none('not_due');
        }
        $folder = self::FOLDER.now('UTC')->format('Ymd_His');
        $built = $this->export->build(Storage::disk('local')->path($folder));
        if ($built['count'] === 0) {
            Storage::disk('local')->deleteDirectory($folder);

            return $none('no_pictures');
        }
        $approved = $this->versions->approved();
        $trainer = 'kaggle';
        $run = DB::table('nano_libo_train_runs')->insertGetId([
            'version_number' => $this->versions->nextNumber(), 'status' => 'queued', 'trigger' => $force ? 'manual' : 'auto', 'trainer' => $trainer,
            'samples_count' => $built['count'], 'dataset_path' => $folder.'/dataset.zip', 'resume_file' => $approved?->hf_file,
            'created_at' => now(), 'updated_at' => now(),
        ]);

        return ['run' => $run, 'reason' => 'queued', 'samples' => $built['count'], 'started_on_kaggle' => $trainer === 'kaggle' && $this->startKaggle()];
    }

    /**
     * What the notebook needs to know (no secret in it: tokens are Kaggle secrets on the other side).
     *
     * @return array<string, mixed>|null
     */
    public function job(): ?array
    {
        $run = $this->current();
        if ($run === null) {
            return null;
        }
        DB::table('nano_libo_train_runs')->where('id', $run->id)->update(['status' => 'running', 'started_at' => $run->started_at ?? now(), 'updated_at' => now()]);
        $settings = (array) config('chatflex.images.nano_libo.training');

        return [
            'run' => (int) $run->id, 'version' => (int) $run->version_number, 'file' => LoraVersions::fileName((int) $run->version_number),
            'hf_repo' => LoraVersions::repo(), 'resume_file' => $run->resume_file, 'base_model' => (string) config('chatflex.images.nano_libo.base_model'),
            'rank' => (int) $settings['rank'], 'steps' => (int) $settings['steps'], 'resolution' => (int) $settings['resolution'],
            'samples' => (int) $run->samples_count,
        ];
    }

    /** The absolute path of the current run's dataset zip. */
    public function dataset(): ?string
    {
        $run = $this->current();
        $path = $run?->dataset_path;

        return is_string($path) && Storage::disk('local')->exists($path) ? Storage::disk('local')->path($path) : null;
    }

    /**
     * The trainer says the LoRA is in the Hugging Face repo: record the candidate version.
     *
     * @param  array{steps?: int|null, sha256?: string|null}  $details
     * @return array{version: int|null, error: string|null}
     */
    public function done(int $runId, array $details = []): array
    {
        $run = DB::table('nano_libo_train_runs')->where('id', $runId)->whereIn('status', ['queued', 'running'])->first();
        if ($run === null) {
            return ['version' => null, 'error' => 'no_such_run'];
        }
        $ids = $this->sampleIds($run);
        $registered = $this->versions->register((int) $run->version_number, [
            'steps' => $details['steps'] ?? (int) config('chatflex.images.nano_libo.training.steps'),
            'rank' => (int) config('chatflex.images.nano_libo.training.rank'), 'sha256' => $details['sha256'] ?? null,
            'samples_count' => count($ids), 'parent_number' => $this->versions->approved()?->number,
            'note' => 'Trained on '.$run->trainer.' (run '.$run->id.')',
        ]);
        if ($registered['id'] === null) {
            return ['version' => null, 'error' => $registered['error']];
        }
        DB::transaction(function () use ($run, $ids, $registered): void {
            DB::table('nano_libo_samples')->whereIn('id', $ids)->update(['version_id' => $registered['id']]);
            DB::table('nano_libo_train_runs')->where('id', $run->id)->update(['status' => 'done', 'finished_at' => now(), 'updated_at' => now()]);
        });
        // The pictures stay as approved samples; the zip itself is no longer needed on the server.
        Storage::disk('local')->deleteDirectory(dirname((string) $run->dataset_path));

        return ['version' => (int) $run->version_number, 'error' => null];
    }

    public function failed(int $runId, string $error): bool
    {
        return DB::table('nano_libo_train_runs')->where('id', $runId)->whereIn('status', ['queued', 'running'])->update([
            'status' => 'failed', 'error' => mb_substr($error, 0, 300), 'finished_at' => now(), 'updated_at' => now(),
        ]) === 1;
    }

    /** @return list<int> */
    private function sampleIds(object $run): array
    {
        $manifest = dirname((string) $run->dataset_path).'/manifest.json';
        $data = Storage::disk('local')->exists($manifest) ? json_decode((string) Storage::disk('local')->get($manifest), true) : null;

        return array_values(array_map('intval', (array) ($data['sample_ids'] ?? [])));
    }

    public static function kaggleReady(): bool
    {
        return trim((string) config('chatflex.images.nano_libo.training.kaggle_username', '')) !== ''
            && trim((string) config('chatflex.images.nano_libo.training.kaggle_key', '')) !== '';
    }

    /**
     * Pushes the (unchanging) notebook to Kaggle again, which starts a new run of it. The notebook
     * holds no secret and no data: it asks this server for its job with a token kept in Kaggle's secrets.
     */
    public function startKaggle(): bool
    {
        if (! self::kaggleReady()) {
            return false;
        }
        $user = trim((string) config('chatflex.images.nano_libo.training.kaggle_username'));
        $slug = trim((string) config('chatflex.images.nano_libo.training.kaggle_kernel'));
        try {
            $response = Http::withBasicAuth($user, trim((string) config('chatflex.images.nano_libo.training.kaggle_key')))
                ->acceptJson()->asJson()->connectTimeout(5)->timeout(30)->post('https://www.kaggle.com/api/v1/kernels/push', [
                    'slug' => $user.'/'.$slug, 'newTitle' => $slug, 'text' => (string) file_get_contents(resource_path('nano_libo/nano_libo_train.ipynb')),
                    'language' => 'python', 'kernelType' => 'notebook', 'isPrivate' => true, 'enableGpu' => true, 'enableInternet' => true,
                    'machineShape' => 'NvidiaTeslaT4', 'kernelExecutionType' => 'SAVE_AND_RUN_ALL',
                    'datasetDataSources' => [], 'competitionDataSources' => [], 'kernelDataSources' => [], 'modelDataSources' => [], 'categoryIds' => [],
                ]);
            $error = (string) $response->json('error', '');
            if ($response->successful() && $error === '') {
                return true;
            }
            // Only the status: Kaggle's own words could repeat what was sent to it.
            Log::warning('Kaggle did not start the Nano Libo notebook', ['status' => $response->status()]);
        } catch (Throwable $exception) {
            Log::warning('Kaggle did not start the Nano Libo notebook', ['error' => class_basename($exception)]);
        }

        return false;
    }
}
