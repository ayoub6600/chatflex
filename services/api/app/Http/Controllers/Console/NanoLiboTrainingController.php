<?php

namespace App\Http\Controllers\Console;

use App\Domains\Ai\Search\ImageMaker;
use App\Domains\NanoLibo\BlindEval;
use App\Domains\NanoLibo\FalLora;
use App\Domains\NanoLibo\LoraTrainer;
use App\Domains\NanoLibo\LoraVersions;
use App\Domains\NanoLibo\TrainingSamples;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\Response;

/**
 * «تدريب نانو ليبو»: the owner reviews the pictures customers agreed to share, starts a training
 * run, and decides in a blind side-by-side whether a new version replaces the current one.
 */
class NanoLiboTrainingController extends ConsoleController
{
    public function __construct(
        private readonly TrainingSamples $samples,
        private readonly LoraTrainer $trainer,
        private readonly LoraVersions $versions,
        private readonly BlindEval $eval,
    ) {}

    public function samples(Request $request): JsonResponse
    {
        $this->samples->sweep();
        $status = in_array($request->query('status'), ['pending', 'approved', 'rejected'], true) ? $request->query('status') : 'pending';
        $counts = DB::table('nano_libo_samples')->selectRaw('status, COUNT(*) AS total')->groupBy('status')->pluck('total', 'status');
        // The owner sees the picture and its caption, never who it was drawn for.
        $rows = DB::table('nano_libo_samples')->where('status', $status)->orderBy('id')->limit(60)->get(['id', 'caption', 'provider', 'reject_reason', 'created_at']);

        return $this->json(['data' => [
            'counts' => ['pending' => (int) ($counts['pending'] ?? 0), 'approved' => (int) ($counts['approved'] ?? 0), 'rejected' => (int) ($counts['rejected'] ?? 0)],
            'consenting_users' => DB::table('users')->whereNotNull('train_consent_at')->count(),
            'samples' => $rows->map(fn ($row) => [
                'id' => (int) $row->id, 'caption' => $row->caption, 'provider' => $row->provider, 'reject_reason' => $row->reject_reason, 'created_at' => $row->created_at,
            ])->all(),
        ]]);
    }

    public function samplePicture(int $id): Response
    {
        $path = DB::table('nano_libo_samples')->where('id', $id)->where('status', '!=', 'rejected')->value('path');
        abort_unless(is_string($path) && Storage::disk('local')->exists($path), 404);

        return Storage::disk('local')->response($path, null, ['Cache-Control' => 'private, no-store', 'X-Content-Type-Options' => 'nosniff']);
    }

    public function review(Request $request): JsonResponse
    {
        $data = $request->validate([
            'ids' => ['required', 'array', 'min:1', 'max:100'], 'ids.*' => ['integer'],
            'action' => ['required', 'in:approve,reject'],
            'reason' => ['nullable', 'in:face,personal,quality,not_libyan,text,other'],
        ]);
        $changed = 0;
        foreach (array_unique($data['ids']) as $id) {
            $changed += (int) ($data['action'] === 'approve' ? $this->samples->approve((int) $id) : $this->samples->reject((int) $id, 'owner_'.($data['reason'] ?? 'other')));
        }
        $this->audit('nano_libo.samples.'.$data['action'], ['count' => $changed]);

        return $this->json(['data' => ['changed' => $changed]]);
    }

    public function training(): JsonResponse
    {
        $versions = DB::table('nano_libo_versions')->orderByDesc('number')->limit(30)->get();
        $runs = DB::table('nano_libo_train_runs')->orderByDesc('id')->limit(10)->get();

        return $this->json(['data' => [
            'due' => $this->trainer->due(),
            'set_up' => [
                'hf_repo' => LoraVersions::repo() !== '',
                'hf_token' => filled(config('chatflex.images.nano_libo.hf_token')),
                'trainer_token' => strlen(trim((string) config('chatflex.images.nano_libo.training.token', ''))) >= 32,
                'kaggle' => LoraTrainer::kaggleReady(),
                'fal' => app(FalLora::class)->configured(),
            ],
            'fal_today' => app(FalLora::class)->today(),
            'versions' => $versions->map(fn ($version) => [
                'id' => (int) $version->id, 'number' => (int) $version->number, 'name' => $version->name, 'status' => $version->status,
                'file' => $version->hf_file, 'steps' => $version->steps, 'rank' => $version->rank, 'samples_count' => (int) $version->samples_count,
                'parent_number' => $version->parent_number, 'note' => $version->note, 'created_at' => $version->created_at,
                'eval_requested' => $version->eval_requested_at !== null,
                'eval' => $this->evalForOwner((int) $version->id, $version->status),
            ])->all(),
            'runs' => $runs->map(fn ($run) => [
                'id' => (int) $run->id, 'version_number' => (int) $run->version_number, 'status' => $run->status, 'trigger' => $run->trigger,
                'trainer' => $run->trainer, 'samples_count' => (int) $run->samples_count, 'error' => $run->error, 'created_at' => $run->created_at,
            ])->all(),
        ]]);
    }

    /**
     * How the blind test stands. While it is open only progress is shown: the score would tell the
     * owner which side they have been picking.
     *
     * @return array<string, mixed>
     */
    private function evalForOwner(int $versionId, string $status): array
    {
        $summary = $this->eval->summary($versionId);
        $finished = $summary['drawn'] >= $summary['prompts'] && $summary['voted'] >= $summary['total'] && $summary['total'] > 0;
        $shown = ['prompts' => $summary['prompts'], 'drawn' => $summary['drawn'], 'voted' => $summary['voted'], 'finished' => $finished];

        return $finished || $status !== 'candidate' ? $shown + ['new' => $summary['new'], 'old' => $summary['old'], 'tie' => $summary['tie']] : $shown;
    }

    public function start(): JsonResponse
    {
        $started = $this->trainer->start(true);
        $this->audit('nano_libo.training.started', ['run' => $started['run'], 'reason' => $started['reason'], 'samples' => $started['samples']]);

        return $this->json(['data' => $started], $started['run'] === null ? 422 : 201);
    }

    public function register(Request $request): JsonResponse
    {
        $data = $request->validate([
            'number' => ['required', 'integer', 'min:1', 'max:9999'], 'steps' => ['nullable', 'integer', 'min:1'],
            'rank' => ['nullable', 'integer', 'min:1', 'max:256'], 'note' => ['nullable', 'string', 'max:300'],
        ]);
        $registered = $this->versions->register((int) $data['number'], $data);
        $this->audit('nano_libo.version.registered', ['number' => (int) $data['number'], 'error' => $registered['error']]);

        return $this->json(['data' => $registered], $registered['id'] === null ? 422 : 201);
    }

    public function evalStart(int $id): JsonResponse
    {
        abort_unless(DB::table('nano_libo_versions')->where('id', $id)->where('status', 'candidate')->exists(), 404);
        abort_unless(app(FalLora::class)->configured(), 422, 'fal is not set up.');
        DB::table('nano_libo_versions')->where('id', $id)->update(['eval_requested_at' => now(), 'updated_at' => now()]);
        $this->audit('nano_libo.eval.requested', ['version' => $id]);

        return $this->json(['data' => ['requested' => true]]);
    }

    public function evalPairs(int $id): JsonResponse
    {
        abort_unless(DB::table('nano_libo_versions')->where('id', $id)->exists(), 404);

        return $this->json(['data' => ['pairs' => $this->eval->pairs($id), 'prompts' => count(BlindEval::prompts())]]);
    }

    public function evalPicture(int $pair, string $side): Response
    {
        $path = $this->eval->picture($pair, $side);
        abort_unless(is_string($path) && Storage::disk('local')->exists($path), 404);
        $image = ImageMaker::checked((string) Storage::disk('local')->get($path));
        abort_if($image === null, 404);

        // Sent without the file name, which would tell the two sides apart across reloads.
        return response($image['bytes'], 200, ['Content-Type' => 'image/'.($image['extension'] === 'jpg' ? 'jpeg' : $image['extension']),
            'Cache-Control' => 'private, no-store', 'X-Content-Type-Options' => 'nosniff']);
    }

    public function vote(Request $request, int $pair): JsonResponse
    {
        $data = $request->validate(['pick' => ['required', 'in:left,right,tie']]);
        abort_unless($this->eval->vote($pair, $data['pick']), 404);

        return $this->json(['data' => ['saved' => true]]);
    }

    public function approve(int $id): JsonResponse
    {
        $result = $this->versions->approve($id, $this->eval);
        $this->audit('nano_libo.version.approve', ['version' => $id, 'result' => $result]);

        return $this->json(['data' => ['result' => $result]], $result === 'approved' ? 200 : 422);
    }

    public function retire(int $id): JsonResponse
    {
        abort_unless($this->versions->retire($id), 404);
        $this->audit('nano_libo.version.retired', ['version' => $id]);

        return $this->json(['data' => ['retired' => true]]);
    }
}
