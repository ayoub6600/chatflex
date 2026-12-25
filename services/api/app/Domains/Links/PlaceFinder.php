<?php

namespace App\Domains\Links;

use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * Turns a place the customer typed («حي الأندلس»، «مطار معيتيقة») into coordinates inside
 * Libya, for apps such as Taxista that need a pickup point. OpenStreetMap's Nominatim, free,
 * cached for a week, one request at a time as its usage policy asks.
 */
final class PlaceFinder
{
    /** @return array{lat: float, lng: float}|null */
    public function find(string $place): ?array
    {
        $place = trim(mb_substr($place, 0, 120));
        if ($place === '' || ! config('chatflex.links.geocode', true)) {
            return null;
        }
        $key = 'place:v2:'.md5(mb_strtolower($place));
        $known = Cache::get($key);
        if ($known !== null) {
            return is_array($known) ? $known : null;
        }
        // As typed first, then without «جنب», «منطقة»… that the map doesn't know.
        foreach (array_unique([$place, self::simpler($place)]) as $words) {
            $hits = $this->ask('search', ['q' => $words, 'countrycodes' => 'ly', 'limit' => 1]);
            if ($hits === null) {
                // The map didn't answer: nothing is learned about the place, so the next try asks again.
                return null;
            }
            $hit = $hits[0] ?? null;
            if (is_array($hit) && is_numeric($hit['lat'] ?? null) && is_numeric($hit['lon'] ?? null)) {
                $point = ['lat' => round((float) $hit['lat'], 6), 'lng' => round((float) $hit['lon'], 6)];
                Cache::put($key, $point, now()->addWeek());

                return $point;
            }
        }
        Cache::put($key, false, now()->addDay());

        return null;
    }

    /** The area's name around a point («حي الأندلس، طرابلس»), or null. */
    public function describe(float $lat, float $lng): ?string
    {
        if (! config('chatflex.links.geocode', true)) {
            return null;
        }
        $address = $this->ask('reverse', ['lat' => round($lat, 5), 'lon' => round($lng, 5), 'zoom' => 17])['address'] ?? null;
        if (! is_array($address)) {
            return null;
        }
        $first = fn (array $keys) => collect($keys)->map(fn ($key) => $address[$key] ?? null)->first(fn ($name) => is_string($name) && $name !== '');
        $names = array_unique(array_filter([$first(['road']), $first(['neighbourhood', 'suburb', 'quarter', 'village']), $first(['city', 'town', 'municipality', 'state'])]));

        return $names === [] ? null : mb_substr(implode('، ', $names), 0, 120);
    }

    /**
     * @param  array<string, mixed>  $query
     * @return array<int|string, mixed>|null null when the map service didn't answer
     */
    private function ask(string $path, array $query): ?array
    {
        try {
            $response = Http::withHeaders(['User-Agent' => 'ChatFlex/1.0 (+https://chatflex.aljidartech.com)'])->acceptJson()
                ->connectTimeout(4)->timeout(8)->get('https://nominatim.openstreetmap.org/'.$path, $query + ['format' => 'jsonv2', 'accept-language' => 'ar']);
        } catch (Throwable) {
            return null;
        }

        return $response->successful() && is_array($response->json()) ? $response->json() : null;
    }

    private static function simpler(string $place): string
    {
        $words = preg_replace('/(^|\s|،)(من|عند|جنب|بجنب|بحذا|قدام|ورا|وراء|قريب|منطقة|شارع|طريق)(?=\s)/u', '$1', $place) ?? $place;

        return trim(preg_replace('/\s+/u', ' ', $words) ?? $place);
    }

    /**
     * Fills lat/lng for the places in an order request that only have text.
     *
     * The customer's own places («البيت»، «الخدمة») win over the map search.
     *
     * @param  array<string, mixed>  $request
     * @param  list<array{name: string, text: string, lat: float, lng: float}>  $known
     * @return array<string, mixed>
     */
    public function fill(array $request, array $known = []): array
    {
        foreach (['pickup', 'dropoff', 'address'] as $key) {
            $spot = $request[$key] ?? null;
            if (is_array($spot) && is_string($spot['text'] ?? null) && ! isset($spot['lat'], $spot['lng'])) {
                $point = self::match($spot['text'], $known) ?? $this->find($spot['text']);
                if ($point !== null) {
                    $request[$key] = $spot + $point;
                }
            }
        }

        return $request;
    }

    /**
     * The first place of a ride that still has no point on the map, or null.
     *
     * @param  array<string, mixed>  $request
     */
    public static function missing(array $request): ?string
    {
        foreach (['pickup', 'dropoff'] as $key) {
            $spot = $request[$key] ?? null;
            if (is_array($spot) && is_string($spot['text'] ?? null) && ! isset($spot['lat'], $spot['lng'])) {
                return $spot['text'];
            }
        }

        return null;
    }

    /**
     * @param  list<array{name: string, text: string, lat: float, lng: float}>  $known
     * @return array{lat: float, lng: float}|null
     */
    private static function match(string $text, array $known): ?array
    {
        $plain = fn (string $s) => trim(preg_replace('/^(ال)?(بيت|حوش)$/u', 'البيت', trim(mb_strtolower($s))) ?? $s);
        $wanted = $plain($text);
        foreach ($known as $place) {
            if ($wanted !== '' && ($plain($place['name']) === $wanted || $plain($place['text']) === $wanted)) {
                return ['lat' => $place['lat'], 'lng' => $place['lng']];
            }
        }

        return null;
    }
}
