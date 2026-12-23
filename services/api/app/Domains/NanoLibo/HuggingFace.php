<?php

namespace App\Domains\NanoLibo;

use GuzzleHttp\Psr7\Utils;
use Illuminate\Http\Client\PendingRequest;
use Illuminate\Http\Client\Response;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/** Keeps every trained version in a private Hugging Face repo, the way huggingface_hub uploads files. */
final class HuggingFace
{
    private const HOST = 'https://huggingface.co';

    public static function ready(): bool
    {
        return filled(config('chatflex.nano_libo.hf_token')) && preg_match('#^[\w.-]+/[\w.-]+$#', self::repo()) === 1;
    }

    public static function repo(): string
    {
        return trim((string) config('chatflex.nano_libo.hf_repo'));
    }

    /** Uploads one file and the model card in one commit. Refuses a repo that is not private. */
    public function upload(string $file, string $name, string $card): void
    {
        $this->ensurePrivate();
        $oid = (string) hash_file('sha256', $file);
        $size = (int) filesize($file);
        $batch = $this->request()->withHeaders(['Accept' => 'application/vnd.git-lfs+json'])
            ->withBody((string) json_encode([
                'operation' => 'upload', 'transfers' => ['basic'], 'hash_algo' => 'sha256', 'objects' => [['oid' => $oid, 'size' => $size]],
            ]), 'application/vnd.git-lfs+json')->post(self::HOST.'/'.self::repo().'.git/info/lfs/objects/batch');
        $this->check($batch, 'did not open an upload');
        $body = json_decode($batch->body(), true);
        $object = $body['objects'][0] ?? null;
        if (! is_array($object) || isset($object['error'])) {
            throw new RuntimeException('Hugging Face did not accept the file.');
        }
        // No upload action means Hugging Face already has this exact file.
        $upload = $object['actions']['upload'] ?? null;
        if (is_array($upload)) {
            $sent = Http::connectTimeout(15)->timeout(1800)->withHeaders((array) ($upload['header'] ?? []))
                ->withBody(Utils::streamFor(Utils::tryFopen($file, 'rb')), 'application/octet-stream')->put((string) $upload['href']);
            $this->check($sent, 'refused the file');
            $verify = $object['actions']['verify'] ?? null;
            if (is_array($verify)) {
                $this->check($this->request()->withHeaders((array) ($verify['header'] ?? []))->asJson()
                    ->post((string) $verify['href'], ['oid' => $oid, 'size' => $size]), 'could not verify the file');
            }
        }
        $lines = [
            ['key' => 'header', 'value' => ['summary' => 'Add '.$name, 'description' => '']],
            ['key' => 'file', 'value' => ['content' => base64_encode($card), 'path' => 'README.md', 'encoding' => 'base64']],
            ['key' => 'lfsFile', 'value' => ['path' => $name, 'algo' => 'sha256', 'oid' => $oid, 'size' => $size]],
        ];
        $commit = $this->request()->withBody(implode("\n", array_map(fn ($line) => (string) json_encode($line, JSON_UNESCAPED_SLASHES), $lines)), 'application/x-ndjson')
            ->post(self::HOST.'/api/models/'.self::repo().'/commit/main');
        $this->check($commit, 'did not save the commit');
    }

    private function ensurePrivate(): void
    {
        [$owner, $name] = explode('/', self::repo(), 2);
        $info = $this->request()->get(self::HOST.'/api/models/'.self::repo());
        if ($info->status() === 404) {
            $who = $this->request()->get(self::HOST.'/api/whoami-v2');
            $this->check($who, 'does not know this token');
            $made = $this->request()->asJson()->post(self::HOST.'/api/repos/create', ['name' => $name, 'type' => 'model', 'private' => true]
                + (strcasecmp((string) $who->json('name'), $owner) === 0 ? [] : ['organization' => $owner]));
            if ($made->status() !== 409) {
                $this->check($made, 'did not create the repo');
            }
            $info = $this->request()->get(self::HOST.'/api/models/'.self::repo());
        }
        $this->check($info, 'did not show the repo');
        if ($info->json('private') !== true) {
            throw new RuntimeException('The Hugging Face repo is public. Make it private first; nothing was uploaded.');
        }
    }

    private function check(Response $response, string $what): void
    {
        if (! $response->successful()) {
            throw new RuntimeException('Hugging Face '.$what.' (HTTP '.$response->status().').');
        }
    }

    private function request(): PendingRequest
    {
        return Http::withToken(trim((string) config('chatflex.nano_libo.hf_token')))->acceptJson()->connectTimeout(10)->timeout(60);
    }
}
