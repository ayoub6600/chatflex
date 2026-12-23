<?php

namespace App\Domains\NanoLibo;

use GuzzleHttp\Psr7\Utils;
use Illuminate\Http\Client\PendingRequest;
use Illuminate\Http\Client\Response;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use RuntimeException;

/**
 * The few Kaggle calls training needs, as the official client (kaggle 2.2 / kagglesdk) makes them:
 * a private dataset, a private notebook that trains on it, its status and its output files.
 */
final class Kaggle
{
    private const API = 'https://api.kaggle.com/v1/';

    public const SLUG = 'nano-libo-training';

    public static function ready(): bool
    {
        return filled(config('chatflex.nano_libo.kaggle_username')) && filled(config('chatflex.nano_libo.kaggle_key'));
    }

    public static function user(): string
    {
        return trim((string) config('chatflex.nano_libo.kaggle_username'));
    }

    /** Uploads the zip as the newest (and only) version of our private dataset. */
    public function uploadDataset(string $path): void
    {
        $disk = Storage::disk('local');
        $blob = $this->call('blobs.BlobApiService/StartBlobUpload', [
            'type' => 'DATASET', 'name' => 'dataset.zip', 'contentLength' => $disk->size($path), 'lastModifiedEpochSeconds' => time(),
        ]);
        $token = $blob->json('token');
        $url = $blob->json('createUrl');
        if (! is_string($token) || ! is_string($url)) {
            throw new RuntimeException('Kaggle did not open an upload.');
        }
        $stream = Utils::streamFor(Utils::tryFopen($disk->path($path), 'rb'));
        $sent = Http::connectTimeout(15)->timeout(3000)->withBody($stream, 'application/zip')->put($url);
        if (! $sent->successful()) {
            throw new RuntimeException('Kaggle refused the pictures (HTTP '.$sent->status().').');
        }
        $files = [['token' => $token]];
        $exists = $this->send('datasets.DatasetApiService/GetDatasetStatus', ['ownerSlug' => self::user(), 'datasetSlug' => self::SLUG])->successful();
        $made = $exists
            ? $this->call('datasets.DatasetApiService/CreateDatasetVersion', ['ownerSlug' => self::user(), 'datasetSlug' => self::SLUG,
                // Old versions go away, so a customer who withdrew is not kept there.
                'body' => ['versionNotes' => 'ChatFlex '.now()->format('Y-m-d H:i'), 'deleteOldVersions' => true, 'files' => $files]])
            : $this->call('datasets.DatasetApiService/CreateDataset', ['ownerSlug' => self::user(), 'slug' => self::SLUG, 'title' => 'Nano Libo training',
                'licenseName' => 'other', 'isPrivate' => true, 'files' => $files]);
        if (filled($made->json('error'))) {
            throw new RuntimeException('Kaggle: '.$made->json('error'));
        }
    }

    /** READY, FAILED, or anything else while Kaggle unpacks the pictures. */
    public function datasetStatus(): string
    {
        return strtoupper((string) $this->call('datasets.DatasetApiService/GetDatasetStatus', ['ownerSlug' => self::user(), 'datasetSlug' => self::SLUG])->json('status', ''));
    }

    /** Starts the notebook on a free T4. It gets no token: it only reads the dataset and leaves files behind. */
    public function startNotebook(string $notebook): void
    {
        $made = $this->call('kernels.KernelsApiService/SaveKernel', [
            'slug' => self::user().'/'.self::SLUG.'-run', 'newTitle' => 'Nano Libo training run', 'text' => $notebook, 'language' => 'python',
            'kernelType' => 'notebook', 'isPrivate' => true, 'enableGpu' => true, 'enableInternet' => true, 'machineShape' => 'NvidiaTeslaT4',
            'datasetDataSources' => [self::user().'/'.self::SLUG],
        ]);
        if (filled($made->json('error'))) {
            throw new RuntimeException('Kaggle: '.$made->json('error'));
        }
    }

    /** @return array{status: string, message: string} */
    public function notebookStatus(): array
    {
        $status = $this->call('kernels.KernelsApiService/GetKernelSessionStatus', $this->notebook());

        return ['status' => strtoupper((string) $status->json('status', '')), 'message' => (string) $status->json('failureMessage', '')];
    }

    /** Downloads the notebook's files we asked for into a folder; returns the names it found. */
    public function download(array $names, string $folder): array
    {
        $found = [];
        $page = null;
        do {
            $list = $this->call('kernels.KernelsApiService/ListKernelSessionOutput', $this->notebook() + ['pageSize' => 100] + ($page === null ? [] : ['pageToken' => $page]));
            foreach ((array) $list->json('files', []) as $file) {
                $name = basename((string) ($file['fileName'] ?? ''));
                if (! in_array($name, $names, true) || in_array($name, $found, true) || ! str_starts_with((string) ($file['url'] ?? ''), 'https://')) {
                    continue;
                }
                Storage::disk('local')->makeDirectory($folder);
                $got = Http::connectTimeout(15)->timeout(1800)->sink(Storage::disk('local')->path($folder.'/'.$name))->get($file['url']);
                if (! $got->successful()) {
                    throw new RuntimeException('Kaggle did not give the file '.$name.' (HTTP '.$got->status().').');
                }
                $found[] = $name;
            }
            $page = $list->json('nextPageToken') ?: null;
        } while ($page !== null && count($found) < count($names));

        return $found;
    }

    /** @return array{userName: string, kernelSlug: string} */
    private function notebook(): array
    {
        return ['userName' => self::user(), 'kernelSlug' => self::SLUG.'-run'];
    }

    /** @param  array<string, mixed>  $body */
    private function call(string $method, array $body): Response
    {
        $response = $this->send($method, $body);
        if (! $response->successful() || (int) $response->json('code', 0) >= 400) {
            throw new RuntimeException('Kaggle '.Str::afterLast($method, '/').' failed (HTTP '.$response->status().'): '.mb_substr((string) $response->json('message', ''), 0, 200));
        }

        return $response;
    }

    /** @param  array<string, mixed>  $body */
    private function send(string $method, array $body): Response
    {
        return $this->request()->post(self::API.$method, $body);
    }

    private function request(): PendingRequest
    {
        $key = trim((string) config('chatflex.nano_libo.kaggle_key'));
        $request = Http::acceptJson()->asJson()->connectTimeout(10)->timeout(120);

        // New Kaggle tokens (KGAT_…) are bearer tokens; the older kaggle.json key goes with the username.
        return str_starts_with($key, 'KGAT_') ? $request->withToken($key) : $request->withBasicAuth(self::user(), $key);
    }
}
