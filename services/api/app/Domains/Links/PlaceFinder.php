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
     * @param  array<string, mixed>  $request
     * @return array<string, mixed>
     */
    public function fill(array $request): array
    {
        foreach (['pickup', 'dropoff', 'address'] as $key) {
            $spot = $request[$key] ?? null;
            if (is_array($spot) && is_string($spot['text'] ?? null) && ! isset($spot['lat'], $spot['lng'])) {
                $point = $this->find($spot['text']);
                if ($point !== null) {
                    $request[$key] = $spot + $point;
                }
            }
        }

        return $request;
    }
}
