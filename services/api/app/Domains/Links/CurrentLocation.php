<?php

namespace App\Domains\Links;

use App\Models\User;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Str;

/**
 * «خذ موقعي الحالي»: where the customer is right now, for a ride's pickup or a delivery address.
 *
 * The phone shares it on a small web page opened over the app (the phone's own permission prompt),
 * reached by a short-lived single-use link. The point is kept for a few minutes only, never in the
 * database tables of the account, and only the customer's own orders use it.
 */
final class CurrentLocation
{
    /** How long a shared point still counts as «now». */
    private const FRESH_SECONDS = 300;

    private const LINK_SECONDS = 180;

    /** The places an order may ask for. */
    private const SPOTS = ['pickup', 'address'];

    /** What the model may write in place of {"current": true}. */
    private const WORDS = '/^(من\s+)?(موقعي|مكاني|موقعك|هني|هنا|الموقع|المكان|موقع\s+الزبون|my|current)(\s+(الحالي|توا|توّا|هذا|current|location))*$/iu';

    public function __construct(private readonly PlaceFinder $places) {}

    /** A new sharing link for this customer; the last shared point is forgotten so «ready» means a new one. */
    public function link(User $user): string
    {
        $token = Str::random(48);
        Cache::forget($this->key((int) $user->id));
        Cache::put($this->tokenKey($token), (int) $user->id, self::LINK_SECONDS);

        return rtrim((string) config('app.url'), '/').'/here/'.$token;
    }

    /** Whose link this is, or null once used or expired. */
    public function owner(string $token): ?User
    {
        $id = Cache::get($this->tokenKey($token));

        return $id === null ? null : User::find((int) $id);
    }

    /** Keeps the point the page sent; each link works once. */
    public function store(string $token, float $lat, float $lng): bool
    {
        $id = Cache::pull($this->tokenKey($token));
        if ($id === null) {
            return false;
        }
        Cache::put($this->key((int) $id), ['lat' => round($lat, 6), 'lng' => round($lng, 6),
            'text' => $this->places->describe($lat, $lng) ?? 'موقعك الحالي'], self::FRESH_SECONDS);

        return true;
    }

    /** @return array{lat: float, lng: float, text: string}|null */
    public function get(User $user): ?array
    {
        $point = Cache::get($this->key((int) $user->id));

        return is_array($point) ? $point : null;
    }

    /**
     * Whether the order asks for the customer's current location.
     *
     * @param  array<string, mixed>  $request
     */
    public static function wanted(array $request): bool
    {
        foreach (self::SPOTS as $key) {
            if (self::isCurrent($request[$key] ?? null)) {
                return true;
            }
        }

        return false;
    }

    /**
     * Puts the shared point where the order asks for it. Unchanged when there is none.
     *
     * @param  array<string, mixed>  $request
     * @return array<string, mixed>
     */
    public function fill(User $user, array $request): array
    {
        $point = $this->get($user);
        foreach ($point === null ? [] : self::SPOTS as $key) {
            if (self::isCurrent($request[$key] ?? null)) {
                $request[$key] = $point;
            }
        }

        return $request;
    }

    private static function isCurrent(mixed $spot): bool
    {
        if (is_string($spot)) {
            $spot = ['text' => $spot];
        }
        if (! is_array($spot)) {
            return false;
        }

        return ($spot['current'] ?? false) === true
            || (! isset($spot['lat'], $spot['lng']) && is_string($spot['text'] ?? null) && preg_match(self::WORDS, trim($spot['text'])) === 1);
    }

    private function key(int $userId): string
    {
        return 'here:point:'.$userId;
    }

    private function tokenKey(string $token): string
    {
        return 'here:link:'.hash('sha256', $token);
    }
}
