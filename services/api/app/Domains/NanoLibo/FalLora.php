<?php

namespace App\Domains\NanoLibo;

use App\Domains\Ai\Search\ImageMaker;
use Illuminate\Http\Client\PendingRequest;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Throwable;

/**
 * The approved Nano Libo LoRA drawn on fal (FLUX.2 klein 4B + loras), for when our own GPU is
 * asleep or gone. Cloudflare cannot do this: its picture models take no LoRA.
 *
 * fal's hosted models cannot read a private Hugging Face repo (no token, no authenticated URL).
 * So the repo stays private and this server, which holds the Hugging Face token, copies the file
 * to fal's own storage; fal reads it from there by a long random link that expires after a week
 * and is then made again. The link is in the database only, never in a log.
 */
final class FalLora
{
    private const LINK_SECONDS = 7 * 86400;

    public function configured(): bool
    {
        return trim((string) config('chatflex.images.nano_libo.fal.key', '')) !== '';
    }

    /** Set up, a version is approved, and today's money is not spent. */
    public function ready(): bool
    {
        return $this->configured() && (float) config('chatflex.images.nano_libo.fal.daily_usd', 0) > 0
            && DB::table('nano_libo_versions')->where('status', 'approved')->exists();
    }

    /** @return array{spent_usd: float, daily_usd: float, stopped: bool} */
    public function today(): array
    {
        $limit = (float) config('chatflex.images.nano_libo.fal.daily_usd', 0);
        try {
            $spent = (float) DB::table('image_draws')->where('provider', 'nano_libo_fal')->where('created_at', '>=', now('UTC')->startOfDay())->sum('cost_usd');
        } catch (Throwable) {
            $spent = $limit;
        }

        return ['spent_usd' => round($spent, 4), 'daily_usd' => $limit, 'stopped' => $spent + $this->cost([1024, 1024]) > $limit];
    }

    /**
     * What one picture costs: fal bills this model per megapixel.
     *
     * @param  array{0: int, 1: int}  $size
     */
    public function cost(array $size): float
    {
        return round((float) config('chatflex.images.nano_libo.fal.cost_usd', 0.01) * max(1.0, $size[0] * $size[1] / 1_000_000), 5);
    }

    /**
     * A customer's picture with the approved LoRA, inside today's spend. It draws from words only:
     * a job with the customer's photo is left to the providers that read pictures.
     *
     * @param  array{0: int, 1: int}  $size
     * @return array{bytes: string, extension: string}|null
     */
    public function draw(string $prompt, int $seed, array $size, ?string $source = null): ?array
    {
        if ($source !== null || ! $this->ready() || Cache::has('nano-libo-fal:paused')) {
            return null;
        }
        $today = $this->today();
        if ($today['daily_usd'] < $today['spent_usd'] + $this->cost($size)) {
            return null;
        }
        $approved = DB::table('nano_libo_versions')->where('status', 'approved')->orderByDesc('number')->first();
        $lora = $approved === null ? null : $this->servingUrl($approved);

        return $lora === null ? null : $this->render($prompt, $seed, $size, $lora);
    }

    /**
     * One picture from fal, with this LoRA link or (null) the plain model.
     *
     * @param  array{0: int, 1: int}  $size
     * @return array{bytes: string, extension: string}|null
     */
    public function render(string $prompt, int $seed, array $size, ?string $lora): ?array
    {
        if (! $this->configured()) {
            return null;
        }
        $body = [
            'prompt' => $prompt, 'seed' => $seed, 'num_images' => 1, 'output_format' => 'jpeg', 'enable_safety_checker' => true,
            'image_size' => ['width' => max(256, (int) (round($size[0] / 16) * 16)), 'height' => max(256, (int) (round($size[1] / 16) * 16))],
            // The picture comes back in the answer itself and is not kept on fal.
            'sync_mode' => true,
            'loras' => $lora === null ? [] : [['path' => $lora, 'scale' => (float) config('chatflex.images.nano_libo.fal.scale', 1.0)]],
        ];
        try {
            $response = $this->request()->timeout(80)->post('https://fal.run/'.trim((string) config('chatflex.images.nano_libo.fal.model'), '/'), $body);
            if (! $response->successful()) {
                // Out of balance or locked (401/402/403), or too many at once (429): leave fal alone for a while.
                if (in_array($response->status(), [401, 402, 403, 429], true)) {
                    Cache::put('nano-libo-fal:paused', true, now()->addMinutes($response->status() === 429 ? 2 : 30));
                }
                Log::warning('fal picture failed', ['status' => $response->status()]);

                return null;
            }
            // A flagged picture comes back black; fal says so here.
            if (in_array(true, (array) $response->json('has_nsfw_concepts', []), true)) {
                return null;
            }
            $url = (string) $response->json('images.0.url', '');
            if (preg_match('#^data:image/[a-z]+;base64,(.+)$#s', $url, $match) === 1) {
                return ImageMaker::checked((string) base64_decode($match[1], true));
            }
            if (preg_match('#^https://[a-z0-9.-]+\.fal\.media/#', $url) !== 1) {
                return null;
            }
            $picture = Http::connectTimeout(5)->timeout(30)->get($url);

            return $picture->successful() ? ImageMaker::checked($picture->body()) : null;
        } catch (Throwable $exception) {
            Log::warning('fal picture failed', ['error' => class_basename($exception)]);

            return null;
        }
    }

    /**
     * The link fal reads this version's LoRA from: made on first use and again before it expires,
     * by copying the file from the private Hugging Face repo to fal's storage.
     */
    public function servingUrl(object $version): ?string
    {
        if (is_string($version->serving_url) && $version->serving_url !== '' && $version->serving_url_at !== null
            && now()->parse($version->serving_url_at)->gt(now()->subSeconds(self::LINK_SECONDS - 86400))) {
            return $version->serving_url;
        }
        $token = trim((string) config('chatflex.images.nano_libo.hf_token', ''));
        if ($token === '' || ! $this->configured()) {
            return null;
        }
        $lock = Cache::lock('nano-libo-fal:upload:'.$version->id, 300);
        if (! $lock->get()) {
            return null;
        }
        try {
            @set_time_limit(300);
            $file = Http::withToken($token)->connectTimeout(5)->timeout(120)->get(LoraVersions::url((string) $version->hf_repo, (string) $version->hf_file));
            if (! $file->successful() || strlen($file->body()) < 1024) {
                Log::warning('Nano Libo LoRA could not be read from Hugging Face', ['status' => $file->status(), 'version' => (int) $version->number]);

                return null;
            }
            $started = $this->request()->timeout(30)
                ->withHeaders(['X-Fal-Object-Lifecycle-Preference' => (string) json_encode(['expiration_duration_seconds' => self::LINK_SECONDS])])
                ->post('https://rest.fal.ai/storage/upload/initiate?storage_type=fal-cdn-v3', ['file_name' => (string) $version->hf_file, 'content_type' => 'application/octet-stream']);
            $upload = (string) $started->json('upload_url', '');
            $url = (string) $started->json('file_url', '');
            if (! $started->successful() || ! str_starts_with($upload, 'https://') || ! str_starts_with($url, 'https://')) {
                Log::warning('fal did not take the Nano Libo LoRA', ['status' => $started->status()]);

                return null;
            }
            $sent = Http::withBody($file->body(), 'application/octet-stream')->connectTimeout(5)->timeout(180)->put($upload);
            if (! $sent->successful()) {
                Log::warning('fal did not take the Nano Libo LoRA', ['status' => $sent->status()]);

                return null;
            }
            DB::table('nano_libo_versions')->where('id', $version->id)->update(['serving_url' => $url, 'serving_url_at' => now(), 'updated_at' => now()]);

            return $url;
        } catch (Throwable $exception) {
            Log::warning('fal did not take the Nano Libo LoRA', ['error' => class_basename($exception)]);

            return null;
        } finally {
            $lock->release();
        }
    }

    private function request(): PendingRequest
    {
        return Http::withHeaders(['Authorization' => 'Key '.trim((string) config('chatflex.images.nano_libo.fal.key'))])->acceptJson()->asJson()->connectTimeout(5);
    }
}
