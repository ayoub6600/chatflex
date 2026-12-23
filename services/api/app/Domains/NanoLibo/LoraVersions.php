<?php

namespace App\Domains\NanoLibo;

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * The trained Nano Libo LoRAs: nano-libo-v{N}.safetensors in the private Hugging Face repo, each
 * a row in nano_libo_versions. A new one is a «candidate»; it only becomes «approved» (and the
 * one before it «retired») when the owner picked it in the blind test.
 */
final class LoraVersions
{
    public static function repo(): string
    {
        return trim((string) config('chatflex.images.nano_libo.hf_repo', ''));
    }

    public static function fileName(int $number): string
    {
        return 'nano-libo-v'.$number.'.safetensors';
    }

    public function approved(): ?object
    {
        return DB::table('nano_libo_versions')->where('status', 'approved')->orderByDesc('number')->first();
    }

    public function nextNumber(): int
    {
        return 1 + max(
            (int) DB::table('nano_libo_versions')->max('number'),
            (int) DB::table('nano_libo_train_runs')->whereIn('status', ['queued', 'running'])->max('version_number'),
        );
    }

    /**
     * Records a LoRA that is already in the Hugging Face repo as a candidate.
     *
     * @param  array{steps?: int|null, rank?: int|null, sha256?: string|null, samples_count?: int, note?: string|null, parent_number?: int|null}  $details
     * @return array{id: int|null, error: string|null}
     */
    public function register(int $number, array $details = []): array
    {
        if (self::repo() === '') {
            return ['id' => null, 'error' => 'no_repo'];
        }
        if (DB::table('nano_libo_versions')->where('number', $number)->exists()) {
            return ['id' => null, 'error' => 'exists'];
        }
        // A missing file is refused; when Hugging Face cannot be asked (no token) the owner's word is taken.
        if ($this->onHuggingFace(self::fileName($number)) === false) {
            return ['id' => null, 'error' => 'not_on_hugging_face'];
        }
        $id = DB::table('nano_libo_versions')->insertGetId([
            'number' => $number, 'name' => 'nano-libo-v'.$number, 'hf_repo' => self::repo(), 'hf_file' => self::fileName($number),
            'base_model' => (string) config('chatflex.images.nano_libo.base_model'), 'status' => 'candidate',
            'parent_number' => $details['parent_number'] ?? null, 'samples_count' => (int) ($details['samples_count'] ?? 0),
            'steps' => $details['steps'] ?? null, 'rank' => $details['rank'] ?? null,
            'sha256' => isset($details['sha256']) && preg_match('/^[a-f0-9]{64}$/', (string) $details['sha256']) === 1 ? $details['sha256'] : null,
            'note' => isset($details['note']) ? mb_substr((string) $details['note'], 0, 300) : null,
            'created_at' => now(), 'updated_at' => now(),
        ]);

        return ['id' => $id, 'error' => null];
    }

    /** True / false when Hugging Face answered, null when it could not be asked. */
    public function onHuggingFace(string $file): ?bool
    {
        $token = trim((string) config('chatflex.images.nano_libo.hf_token', ''));
        if ($token === '' || self::repo() === '') {
            return null;
        }
        try {
            $response = Http::withToken($token)->withoutRedirecting()->connectTimeout(5)->timeout(15)->head(self::url(self::repo(), $file));
        } catch (Throwable) {
            return null;
        }

        return match (true) {
            $response->successful() || $response->redirect() => true,
            $response->status() === 404 => false,
            default => null,
        };
    }

    public static function url(string $repo, string $file): string
    {
        return 'https://huggingface.co/'.implode('/', array_map('rawurlencode', explode('/', $repo))).'/resolve/main/'.rawurlencode($file);
    }

    /**
     * The owner's approval. Only after the blind test, and only when the owner picked the new
     * pictures more often than the old ones.
     *
     * @return 'approved'|'not_candidate'|'test_unfinished'|'not_chosen'
     */
    public function approve(int $id, BlindEval $eval): string
    {
        $version = DB::table('nano_libo_versions')->where('id', $id)->first();
        if ($version === null || $version->status !== 'candidate') {
            return 'not_candidate';
        }
        $summary = $eval->summary($id);
        if ($summary['total'] === 0 || $summary['voted'] < $summary['total'] || $summary['drawn'] < $summary['prompts']) {
            return 'test_unfinished';
        }
        if ($summary['new'] <= $summary['old']) {
            return 'not_chosen';
        }
        DB::transaction(function () use ($id): void {
            DB::table('nano_libo_versions')->where('status', 'approved')->update(['status' => 'retired', 'retired_at' => now(), 'updated_at' => now()]);
            DB::table('nano_libo_versions')->where('id', $id)->update(['status' => 'approved', 'approved_at' => now(), 'updated_at' => now()]);
        });

        return 'approved';
    }

    public function retire(int $id): bool
    {
        return DB::table('nano_libo_versions')->where('id', $id)->whereIn('status', ['candidate', 'approved'])
            ->update(['status' => 'retired', 'retired_at' => now(), 'updated_at' => now()]) === 1;
    }
}
