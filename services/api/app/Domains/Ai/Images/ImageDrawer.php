<?php

namespace App\Domains\Ai\Images;

use App\Models\User;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Throwable;

/**
 * «ارسملي / اصنعلي صورة»: when the person asks for a new picture, the assistant ends its reply with a
 * [[DRAW]] line holding an English prompt. The reply goes out at once with a picture card whose URL
 * is not ready yet; the picture is drawn after the response and the app plays the snake game with a
 * 0–100 % bar while it waits, polling the status URL.
 */
final class ImageDrawer
{
    public const MARKER = '[[DRAW]]';

    /** Tokens are 40 lowercase letters and digits: the only key to a drawing. */
    public const TOKEN_PATTERN = '[a-z0-9]{40}';

    public static function instruction(): string
    {
        return "\nلو الشخص طلب منك ترسم أو تصنع أو تولّد صورة جديدة (مش صورة موجودة)، قوله جملة قصيرة إنك تبدأ ترسم، واكتب في آخر ردك سطر وحده يبدأ بـ "
            .self::MARKER.' وبعده وصف دقيق للصورة بالإنجليزي (الموضوع، الأسلوب، الألوان، الإضاءة) في سطر واحد. ما تستعملش '
            .self::MARKER." لصورة حقيقية موجودة.\n";
    }

    /**
     * Pulls the [[DRAW]] line out of a reply.
     *
     * @return array{text: string, prompt: ?string}
     */
    public static function extract(string $reply): array
    {
        $prompt = null;
        $kept = [];
        foreach (preg_split('/\R/u', $reply) ?: [] as $line) {
            $trimmed = ltrim($line);
            if (str_starts_with($trimmed, self::MARKER)) {
                $words = trim(mb_substr($trimmed, mb_strlen(self::MARKER)), " :：-\t");
                $prompt ??= $words === '' ? null : mb_substr($words, 0, 600);

                continue;
            }
            $kept[] = $line;
        }

        return ['text' => trim(implode("\n", $kept)), 'prompt' => $prompt];
    }

    public function enabled(): bool
    {
        return (bool) config('chatflex.drawing.enabled');
    }

    /** Counts one drawing for today; false once the person reached the daily limit. */
    public function allow(User $user): bool
    {
        $key = 'drawings:'.$user->id.':'.now('UTC')->format('Y-m-d');
        Cache::add($key, 0, now()->addDays(2));

        return Cache::increment($key) <= (int) config('chatflex.drawing.daily_limit');
    }

    /** Registers a drawing and returns its token; the picture itself is drawn by {@see draw()}. */
    public function start(string $prompt): string
    {
        $token = Str::lower(Str::random(40));
        Cache::put(self::cacheKey($token), ['prompt' => $prompt, 'status' => 'pending', 'started_at' => now()->getTimestampMs()], now()->addDay());

        return $token;
    }

    /** Draws the picture for a token and stores it; marks the token failed when the provider gives nothing usable. */
    public function draw(string $token): void
    {
        $job = Cache::get(self::cacheKey($token));
        if (! is_array($job) || ($job['status'] ?? null) !== 'pending') {
            return;
        }
        $bytes = null;
        try {
            $size = (int) config('chatflex.drawing.size');
            $request = Http::withHeaders(['User-Agent' => 'ChatFlex/1.0'])->connectTimeout(8)->timeout((int) config('chatflex.drawing.timeout'));
            $key = trim((string) config('chatflex.drawing.token', ''));
            if ($key !== '') {
                $request = $request->withToken($key);
            }
            $response = $request->get(rtrim((string) config('chatflex.drawing.endpoint'), '/').'/'.rawurlencode((string) $job['prompt']), [
                'width' => $size, 'height' => $size, 'nologo' => 'true', 'safe' => 'true', 'model' => config('chatflex.drawing.model'), 'seed' => random_int(1, 999999),
            ]);
            $type = strtolower((string) $response->header('Content-Type'));
            if ($response->successful() && str_starts_with($type, 'image/') && strlen($response->body()) > 1000) {
                $bytes = $response->body();
            }
        } catch (Throwable $exception) {
            Log::warning('drawing failed', ['error' => $exception->getMessage()]);
        }
        if ($bytes === null) {
            Cache::put(self::cacheKey($token), ['status' => 'failed'] + $job, now()->addDay());

            return;
        }
        Storage::disk('local')->put(self::path($token), $bytes);
        Cache::put(self::cacheKey($token), ['status' => 'ready'] + $job, now()->addDay());
    }

    /**
     * Where a drawing stands: ready once its file exists (also after the cache expired).
     *
     * @return array{status: string, elapsed_ms: int}
     */
    public function status(string $token): array
    {
        if (Storage::disk('local')->exists(self::path($token))) {
            return ['status' => 'ready', 'elapsed_ms' => 0];
        }
        $job = Cache::get(self::cacheKey($token));
        if (! is_array($job)) {
            return ['status' => 'missing', 'elapsed_ms' => 0];
        }

        return ['status' => $job['status'] === 'ready' ? 'pending' : (string) $job['status'],
            'elapsed_ms' => max(0, now()->getTimestampMs() - (int) ($job['started_at'] ?? 0))];
    }

    public static function path(string $token): string
    {
        return 'drawings/'.$token.'.jpg';
    }

    /** The picture card under the reply; the app sees /drawings/ and waits with the snake game. */
    public static function markdown(string $token): string
    {
        return "\n\n![🎨](".rtrim((string) config('app.url'), '/').'/api/v1/drawings/'.$token.')';
    }

    private static function cacheKey(string $token): string
    {
        return 'drawing:'.$token;
    }
}
