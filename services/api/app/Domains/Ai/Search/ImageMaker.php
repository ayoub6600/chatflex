<?php

namespace App\Domains\Ai\Search;

use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Throwable;

/**
 * «اصنع لي صورة»: the assistant answers and ends its reply with a [[DRAW]] line (an English
 * picture description). The saved reply keeps it as [[DRAW:…]]; the app then asks for the
 * picture (draw()) while the customer plays the snake game, and the marker is replaced by
 * the finished picture.
 */
final class ImageMaker
{
    public const MARKER = '[[DRAW]]';

    public const PENDING = '/\n*\[\[DRAW:([^\]\n]{1,400})\]\]/u';

    public static function instruction(): string
    {
        return "\nلو الشخص طلب تصنعله أو ترسمله أو تصمم صورة (مش صورة حقيقية من النت)، قوله جملة قصيرة إنك قاعد ترسم، واكتب في آخر ردك سطر وحده يبدأ بـ "
            .self::MARKER.' وبعده وصف الصورة بالإنجليزي بالتفصيل (الشي، الألوان، الستايل، الإضاءة). أنت فعلا تقدر ترسم صور.'."\n";
    }

    /**
     * Turns the [[DRAW]] line into the [[DRAW:…]] marker the app draws from.
     */
    public static function extract(string $reply): string
    {
        $prompt = null;
        $kept = [];
        foreach (preg_split('/\R/u', $reply) ?: [] as $line) {
            $trimmed = ltrim($line);
            if (str_starts_with($trimmed, self::MARKER)) {
                $words = trim(str_replace(['[', ']'], ' ', mb_substr($trimmed, mb_strlen(self::MARKER))), " :：-\t");
                $prompt ??= $words === '' ? null : mb_substr($words, 0, 400);

                continue;
            }
            $kept[] = $line;
        }
        $text = trim(implode("\n", $kept));

        return $prompt === null ? $text : ($text === '' ? '🎨' : $text)."\n\n[[DRAW:".$prompt.']]';
    }

    /** Pictures this person may still make today (the owner has no limit). */
    public function allowed(int $userId, bool $isAdmin): bool
    {
        if ($isAdmin) {
            return true;
        }
        $key = 'draw:'.$userId.':'.now('UTC')->format('Y-m-d');
        Cache::add($key, 0, now()->addDays(2));

        return Cache::increment($key) <= (int) config('chatflex.images.daily_per_user');
    }

    /**
     * Makes the picture and keeps it; returns its file name under generated/.
     */
    public function draw(string $prompt): ?string
    {
        $image = (config('chatflex.images.gemini') ? $this->gemini($prompt) : null) ?? $this->pollinations($prompt);
        if ($image === null) {
            return null;
        }
        $name = Str::lower(Str::random(40)).'.'.$image['extension'];
        Storage::disk('local')->put('generated/'.$name, $image['bytes']);

        return $name;
    }

    /** @return array{bytes: string, extension: string}|null */
    private function pollinations(string $prompt): ?array
    {
        $key = trim((string) config('chatflex.images.pollinations_key', ''));
        try {
            $request = Http::connectTimeout(5)->timeout(90);
            if ($key !== '') {
                $request = $request->withToken($key);
            }
            $response = $request->get('https://image.pollinations.ai/prompt/'.rawurlencode($prompt), [
                'width' => 768, 'height' => 768, 'seed' => random_int(1, 999999), 'safe' => 'true', 'nologo' => 'true',
            ]);
        } catch (Throwable) {
            return null;
        }

        return $response->successful() ? self::checked($response->body()) : null;
    }

    /** @return array{bytes: string, extension: string}|null */
    private function gemini(string $prompt): ?array
    {
        $key = trim((string) config('chatflex.speech.gemini.key', ''));
        if ($key === '') {
            return null;
        }
        try {
            $response = Http::withHeaders(['x-goog-api-key' => $key])->acceptJson()->asJson()->connectTimeout(5)->timeout(90)
                ->post(config('chatflex.live.base_url').'/v1beta/models/'.config('chatflex.images.gemini_model').':generateContent', [
                    'contents' => [['role' => 'user', 'parts' => [['text' => $prompt]]]],
                    'generationConfig' => ['responseModalities' => ['IMAGE']],
                ]);
        } catch (Throwable) {
            return null;
        }
        foreach ((array) $response->json('candidates.0.content.parts', []) as $part) {
            $data = $part['inlineData']['data'] ?? null;
            if (is_string($data)) {
                return self::checked((string) base64_decode($data, true));
            }
        }

        return null;
    }

    /** @return array{bytes: string, extension: string}|null */
    private static function checked(string $bytes): ?array
    {
        $types = ['image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp'];
        $mime = $bytes === '' ? null : (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes);

        return isset($types[$mime]) && strlen($bytes) < 12 * 1024 * 1024 ? ['bytes' => $bytes, 'extension' => $types[$mime]] : null;
    }
}
