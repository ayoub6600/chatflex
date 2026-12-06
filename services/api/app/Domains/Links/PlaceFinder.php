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
        $found = Cache::remember('place:'.md5(mb_strtolower($place)), now()->addWeek(), function () use ($place) {
            try {
                $response = Http::withHeaders(['User-Agent' => 'ChatFlex/1.0 (+https://chatflex.aljidartech.com)'])->acceptJson()
                    ->connectTimeout(4)->timeout(8)->get('https://nominatim.openstreetmap.org/search', [
                        'q' => $place, 'format' => 'jsonv2', 'countrycodes' => 'ly', 'limit' => 1, 'accept-language' => 'ar',
                    ]);
            } catch (Throwable) {
                return false;
            }
            $hit = $response->successful() ? ($response->json()[0] ?? null) : null;

            return is_array($hit) && is_numeric($hit['lat'] ?? null) && is_numeric($hit['lon'] ?? null)
                ? ['lat' => round((float) $hit['lat'], 6), 'lng' => round((float) $hit['lon'], 6)] : false;
        });

        return is_array($found) ? $found : null;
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
