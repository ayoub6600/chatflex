<?php

namespace App\Http\Controllers\Console;

use App\Domains\NanoLibo\Fal;
use App\Domains\NanoLibo\HuggingFace;
use App\Domains\NanoLibo\Kaggle;
use App\Domains\NanoLibo\Trainer;
use App\Domains\NanoLibo\Versions;
use DomainException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use RuntimeException;
use Symfony\Component\HttpFoundation\Response;

/** «تدريب نانو ليبو»: customers' pictures waiting for a yes, the training itself, and the blind choice between versions. */
class NanoLiboTrainingController extends ConsoleController
{
    public function samples(Request $request): JsonResponse
    {
        $status = in_array($request->query('status'), ['approved', 'rejected'], true) ? $request->query('status') : 'pending';
        // Only the picture and its cleaned caption: the owner does not see whose it is.
        $query = DB::table('nano_libo_samples')->where('source', 'customer')->where('status', $status)->orderByDesc('id')
            ->select(['id', 'caption', 'category', 'rating', 'status', 'reject_reason', 'created_at']);

        return $this->json($this->paginate($query, $request, fn ($row) => [
            'id' => (int) $row->id, 'caption' => $row->caption, 'category' => $row->category, 'rating' => (int) $row->rating,
            'status' => $row->status, 'reject_reason' => $row->reject_reason, 'created_at' => $this->iso($row->created_at),
        ], 60));
    }

    public function sample(int $id): Response
    {
        return $this->picture(DB::table('nano_libo_samples')->where('id', $id)->where('source', 'customer')->value('path'));
    }

    /** Approves or rejects the chosen pictures. */
    public function review(Request $request): JsonResponse
    {
        $data = $request->validate([
            'ids' => ['required', 'array', 'min:1', 'max:200'],
            'ids.*' => ['integer'],
            'decision' => ['required', 'in:approve,reject'],
            'reason' => ['nullable', 'string', 'max:200'],
        ]);
        $approve = $data['decision'] === 'approve';
        $changed = DB::table('nano_libo_samples')->where('source', 'customer')->whereIn('id', $data['ids'])->update([
            'status' => $approve ? 'approved' : 'rejected', 'reject_reason' => $approve ? null : ($data['reason'] ?? null),
            'reviewed_at' => now(), 'updated_at' => now(),
        ]);
        $this->audit('nano_libo.samples.'.($approve ? 'approved' : 'rejected'), ['count' => $changed]);

        return $this->json(['data' => ['changed' => $changed]]);
    }

    public function training(): JsonResponse
    {
        $runs = DB::table('nano_libo_runs')->orderByDesc('id')->limit(5)->get();
        $versions = DB::table('nano_libo_versions')->orderByDesc('number')->limit(20)->get();

        return $this->json(['data' => [
            'pending' => DB::table('nano_libo_samples')->where('status', 'pending')->count(),
            'approved' => Trainer::approvedPhotos(),
            'new' => Trainer::newPhotos(),
            'minimum' => Trainer::FLOOR,
            'min_new' => (int) config('chatflex.nano_libo.train_min_new'),
            'every_days' => (int) config('chatflex.nano_libo.train_every_days'),
            'waiting_for' => Trainer::waitingFor(),
            'active' => Trainer::active() !== null,
            'kaggle_ready' => Kaggle::ready(),
            'hugging_face_ready' => HuggingFace::ready(),
            'fal_ready' => Fal::ready(),
            'fal_training' => Fal::trainingAllowed(),
            'fal_training_usd' => Fal::trainingCost(),
            'fal_compare_usd' => Fal::comparisonCost(),
            'fal_daily_usd' => (float) config('chatflex.nano_libo.fal_daily_usd'),
            'runs' => $runs->map(fn ($run) => [
                'id' => (int) $run->id, 'engine' => $run->engine, 'status' => $run->status, 'photos' => (int) $run->photos,
                'cost_usd' => (float) $run->cost_usd, 'error' => $run->error, 'created_at' => $this->iso($run->created_at), 'finished_at' => $this->iso($run->finished_at),
            ])->all(),
            'versions' => $versions->map(fn ($version) => [
                'id' => (int) $version->id, 'number' => (int) $version->number, 'photos' => (int) $version->photos, 'status' => $version->status,
                'pairs' => (int) $version->eval_pairs, 'uploaded' => $version->hf_path !== null, 'created_at' => $this->iso($version->created_at),
            ])->all(),
        ]]);
    }

    /** «درّب توا». A paid run needs the price the owner saw. */
    public function start(Request $request, Trainer $trainer): JsonResponse
    {
        $data = $request->validate(['engine' => ['required', 'in:kaggle,fal'], 'cost_usd' => ['required_if:engine,fal', 'numeric']]);

        return $this->started($data, Fal::trainingCost(), fn () => $trainer->request($data['engine']), 'nano_libo.training.requested');
    }

    /** Draws missing comparison pictures through fal; paid too. */
    public function compare(Request $request, int $id, Trainer $trainer): JsonResponse
    {
        $data = $request->validate(['cost_usd' => ['required', 'numeric']]) + ['engine' => 'fal'];

        return $this->started($data, Fal::comparisonCost(), fn () => $trainer->compare($id), 'nano_libo.comparison.requested');
    }

    /** The test prompts of a version; which side is the new one is not in the answer. */
    public function version(int $id): JsonResponse
    {
        $version = DB::table('nano_libo_versions')->find($id);
        abort_if($version === null, 404);

        return $this->json(['data' => [
            'id' => (int) $version->id, 'number' => (int) $version->number, 'status' => $version->status,
            'prompts' => array_slice(Versions::prompts(), 0, (int) $version->eval_pairs),
        ]]);
    }

    public function versionPicture(int $id, int $pair, string $side): Response
    {
        $version = DB::table('nano_libo_versions')->find($id);
        abort_if($version === null, 404);

        return $this->picture(Versions::picture($version, $pair, $side));
    }

    public function choose(Request $request, int $id, Versions $versions): JsonResponse
    {
        $side = $request->validate(['side' => ['required', 'in:a,b,none']])['side'];
        try {
            $result = $versions->choose($id, $side);
        } catch (RuntimeException) {
            return $this->json(['message' => 'النسخة هذي مش قاعدة تستنى في اختيار.'], 409);
        }
        $this->audit('nano_libo.version.'.($result['approved'] ? 'approved' : 'retired'), ['version' => $id, 'side' => $side]);

        return $this->json(['data' => $result]);
    }

    /** @param  array<string, mixed>  $data */
    private function started(array $data, float $cost, callable $start, string $event): JsonResponse
    {
        if ($data['engine'] === 'fal' && abs((float) $data['cost_usd'] - $cost) > 0.001) {
            return $this->json(['message' => 'السعر تبدّل، حدّث الصفحة وشوف السعر الجديد.'], 409);
        }
        try {
            $id = $start();
        } catch (DomainException $e) {
            return $this->json(['message' => $e->getMessage()], 422);
        }
        $this->audit($event, ['run' => $id, 'engine' => $data['engine']]);

        return $this->json(['data' => ['run' => $id]], 202);
    }

    private function picture(mixed $path): Response
    {
        abort_unless(is_string($path) && Storage::disk('local')->exists($path), 404);

        return Storage::disk('local')->response($path, 'picture', ['Cache-Control' => 'private, max-age=3600', 'X-Content-Type-Options' => 'nosniff']);
    }
}
