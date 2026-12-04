<?php

namespace App\Domains\Ai\Speech;

use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * The owner's pronunciation dictionary: before a reply is spoken, each listed
 * word is swapped for how it should sound in Libyan Arabic (with tashkeel or a
 * phonetic spelling). The written reply in chat is never changed.
 */
final class Pronouncer
{
    public const CACHE_KEY = 'speech-pronunciations-v1';

    public const MAX_ENTRIES = 2000;

    /** @return array<string, string> phrase => spoken */
    public function entries(): array
    {
        return Cache::rememberForever(self::CACHE_KEY, function (): array {
            if (! Schema::hasTable('speech_pronunciations')) {
                return [];
            }

            return DB::table('speech_pronunciations')->where('active', true)->orderBy('id')
                ->limit(self::MAX_ENTRIES)->pluck('spoken', 'phrase')->all();
        });
    }

    public static function forget(): void
    {
        Cache::forget(self::CACHE_KEY);
    }

    /** Changes whenever the dictionary does, so cached audio is never stale. */
    public function version(): string
    {
        $entries = $this->entries();

        return $entries === [] ? '0' : substr(hash('sha256', json_encode($entries, JSON_UNESCAPED_UNICODE) ?: ''), 0, 12);
    }

    public function apply(string $text): string
    {
        return self::rewrite($text, $this->entries());
    }

    /**
     * Whole words only, longest phrase first, and an attached "و" or "ف" is
     * kept, so "وشن" still becomes "وشِنْ" while "شنطة" is left alone.
     *
     * @param  array<string, string>  $entries
     */
    public static function rewrite(string $text, array $entries): string
    {
        $entries = array_filter($entries, fn ($spoken, $phrase) => trim((string) $phrase) !== '' && trim((string) $spoken) !== '', ARRAY_FILTER_USE_BOTH);
        if ($entries === [] || trim($text) === '') {
            return $text;
        }
        $lookup = [];
        foreach ($entries as $phrase => $spoken) {
            $lookup[mb_strtolower(trim((string) $phrase))] = trim((string) $spoken);
        }
        $phrases = array_keys($lookup);
        usort($phrases, fn ($a, $b) => mb_strlen($b) <=> mb_strlen($a));
        $alternation = implode('|', array_map(fn ($phrase) => preg_quote($phrase, '/'), $phrases));
        $pattern = '/(?<![\p{L}\p{M}\p{N}])([وف]?)('.$alternation.')(?![\p{L}\p{M}\p{N}])/iu';

        return preg_replace_callback($pattern, function (array $match) use ($lookup): string {
            $spoken = $lookup[mb_strtolower($match[2])] ?? $match[2];

            return $match[1].$spoken;
        }, $text) ?? $text;
    }
}
