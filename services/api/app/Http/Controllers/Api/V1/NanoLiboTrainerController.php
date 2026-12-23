<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\NanoLibo\LoraTrainer;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/**
 * The few calls the training notebook (Kaggle) makes: what is my job, give me the dataset and
 * the training script, it is done / it failed. Every call needs the trainer token, which lives
 * in the server's .env and in Kaggle's secrets, never in the notebook or the repository.
 */
class NanoLiboTrainerController extends Controller
{
    public function __construct(private readonly LoraTrainer $trainer) {}

    public function job(Request $request): JsonResponse
    {
        $this->authorizeTrainer($request);
        $job = $this->trainer->job();

        return response()->json(['data' => $job], $job === null ? 404 : 200)->header('Cache-Control', 'no-store');
    }

    public function dataset(Request $request): Response
    {
        $this->authorizeTrainer($request);
        $path = $this->trainer->dataset();
        abort_if($path === null, 404);

        return response()->download($path, 'dataset.zip', ['Cache-Control' => 'no-store', 'Content-Type' => 'application/zip']);
    }

    public function script(Request $request): Response
    {
        $this->authorizeTrainer($request);

        return response((string) file_get_contents(resource_path('nano_libo/train.py')), 200, ['Content-Type' => 'text/x-python; charset=utf-8', 'Cache-Control' => 'no-store']);
    }

    public function done(Request $request): JsonResponse
    {
        $this->authorizeTrainer($request);
        $data = $request->validate([
            'run' => ['required', 'integer'], 'steps' => ['nullable', 'integer', 'min:1'], 'sha256' => ['nullable', 'string', 'size:64'],
        ]);
        $result = $this->trainer->done((int) $data['run'], ['steps' => $data['steps'] ?? null, 'sha256' => $data['sha256'] ?? null]);

        return response()->json(['data' => $result], $result['version'] === null ? 422 : 200);
    }

    public function failed(Request $request): JsonResponse
    {
        $this->authorizeTrainer($request);
        $data = $request->validate(['run' => ['required', 'integer'], 'error' => ['required', 'string', 'max:2000']]);

        return response()->json(['data' => ['recorded' => $this->trainer->failed((int) $data['run'], $data['error'])]]);
    }

    private function authorizeTrainer(Request $request): void
    {
        $token = trim((string) config('chatflex.images.nano_libo.training.token', ''));
        // Without a long token set on the server, these doors do not exist.
        abort_if(strlen($token) < 32, 404);
        abort_unless(hash_equals($token, (string) $request->bearerToken()), 401);
    }
}
