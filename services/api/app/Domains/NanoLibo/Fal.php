<?php

namespace App\Domains\NanoLibo;

use Illuminate\Http\Client\PendingRequest;
use Illuminate\Http\Client\Response;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use RuntimeException;

/**
 * fal.ai: draws with our LoRA on the fast FLUX.2 klein 4B, and (only when the owner allows it and
 * presses the button) trains one on the base klein 4B, the model a klein LoRA has to be trained on.
 */
final class Fal
{
    private const DRAW = 'https://fal.run/fal-ai/flux-2/klein/4b/lora';

    private const TRAINER = 'https://queue.fal.run/fal-ai/flux-2-klein-4b-base-trainer';

    public const STEPS = 1500;

    public static function ready(): bool
    {
        return filled(config('chatflex.nano_libo.fal_key'));
    }

    public static function trainingAllowed(): bool
    {
        return self::ready() && (bool) config('chatflex.nano_libo.train_fal');
    }

    /** Our estimate for one paid training: the steps, and 50 pairs of comparison pictures. */
    public static function trainingCost(): float
    {
        return round(self::STEPS * (float) config('chatflex.nano_libo.train_fal_usd_per_step') + self::comparisonCost(), 2);
    }

    /** 50 pairs of 768 × 768 pictures. */
    public static function comparisonCost(): float
    {
        return round(100 * self::cost([768, 768]), 2);
    }

    /** @param  array{0: int, 1: int}  $size */
    public static function cost(array $size): float
    {
        return round($size[0] * $size[1] / 1_000_000 * (float) config('chatflex.nano_libo.fal_usd_per_mp'), 4);
    }

    /**
     * True while today's customer pictures, with this one, stay under the daily ceiling.
     *
     * @param  array{0: int, 1: int}  $size
     */
    public static function budgetLeft(array $size): bool
    {
        $spent = (float) DB::table('image_draws')->where('provider', 'nano_libo_fal')->where('created_at', '>=', now()->startOfDay())->sum('cost_usd');

        return $spent + self::cost($size) <= (float) config('chatflex.nano_libo.fal_daily_usd') + 0.000001;
    }

    /**
     * The size fal really draws: multiples of 16, at most 1024 on the long side.
     *
     * @param  array{0: int, 1: int}  $size
     * @return array{0: int, 1: int}
     */
    public static function fit(array $size): array
    {
        $scale = min(1.0, 1024 / max($size[0], $size[1], 1));

        return [max(512, (int) (round($size[0] * $scale / 16) * 16)), max(512, (int) (round($size[1] * $scale / 16) * 16))];
    }

    /**
     * One picture as raw bytes, or null when fal refuses it or fails.
     *
     * @param  array{0: int, 1: int}  $size  from fit()
     * @param  string|null  $lora  address of the LoRA file; null draws with the plain model
     */
    public function draw(string $prompt, int $seed, array $size, ?string $lora): ?string
    {
        $response = $this->request()->timeout(60)->post(self::DRAW, [
            'prompt' => $prompt, 'seed' => $seed, 'image_size' => ['width' => $size[0], 'height' => $size[1]], 'num_inference_steps' => 4,
            'num_images' => 1, 'output_format' => 'jpeg', 'enable_safety_checker' => true, 'sync_mode' => true,
            'loras' => $lora === null ? [] : [['path' => $lora, 'scale' => (float) config('chatflex.nano_libo.lora_scale')]],
        ]);
        $url = $response->json('images.0.url');
        if (! $response->successful() || ! is_string($url) || $response->json('has_nsfw_concepts.0') === true) {
            return null;
        }
        if (str_starts_with($url, 'data:')) {
            return base64_decode(Str::after($url, ','), true) ?: null;
        }
        if (! str_starts_with($url, 'https://')) {
            return null;
        }
        $file = Http::connectTimeout(5)->timeout(30)->get($url);

        return $file->successful() ? $file->body() : null;
    }

    /** Starts the paid training; returns fal's request id. */
    public function startTraining(string $zip): string
    {
        $response = $this->request()->timeout(60)->post(self::TRAINER, ['image_data_url' => $zip, 'steps' => self::STEPS, 'learning_rate' => 0.00005]);
        $id = $response->json('request_id');
        if (! $response->successful() || ! is_string($id) || preg_match('/^[\w-]{8,80}$/', $id) !== 1) {
            throw new RuntimeException('fal did not start the training (HTTP '.$response->status().').');
        }

        return $id;
    }

    /** Null while fal is still training, then the address of the finished file. */
    public function trained(string $id): ?string
    {
        $status = $this->ok($this->request()->timeout(30)->get(self::TRAINER.'/requests/'.$id.'/status'));
        if ($status->json('status') !== 'COMPLETED') {
            return null;
        }
        $url = $this->ok($this->request()->timeout(30)->get(self::TRAINER.'/requests/'.$id))->json('diffusers_lora_file.url');
        if (! is_string($url) || ! str_starts_with($url, 'https://')) {
            throw new RuntimeException('fal finished without a trained file.');
        }

        return $url;
    }

    private function ok(Response $response): Response
    {
        if (! $response->successful()) {
            throw new RuntimeException('fal answered HTTP '.$response->status().'.');
        }

        return $response;
    }

    private function request(): PendingRequest
    {
        return Http::withHeaders(['Authorization' => 'Key '.trim((string) config('chatflex.nano_libo.fal_key'))])->acceptJson()->asJson()->connectTimeout(5);
    }
}
