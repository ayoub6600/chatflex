<?php

namespace App\Domains\Market;

use App\Domains\Billing\ExchangeRate;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Throwable;

/**
 * «سوق اليوم»: today's dollar, gold and fuel prices in Libya.
 *
 * - Dollar: the parallel-market cash rate from our Telegram feed (rates:lyd), plus the latest
 *   bank-cheque reading the same feed saw.
 * - Gold: the world price per ounce (free, no key) turned into dinars per gram for 24, 21 and
 *   18 karat at the parallel cash rate, plus the owner's optional local premium. Approximate.
 * - Fuel: Brega's fixed state prices from config (they change rarely, by decision).
 *
 * All money is in thousandths (11.25 LYD = 11250).
 */
final class MarketPrices
{
    public const ITEMS = ['usd', 'gold24', 'gold21', 'gold18'];

    public const KARATS = ['gold24' => 24, 'gold21' => 21, 'gold18' => 18];

    public const GRAMS_PER_OUNCE = 31.1034768;

    /** A world gold price outside this range (dollars per ounce) is treated as a bad reading. */
    public const GOLD_MIN = 500;

    public const GOLD_MAX = 50000;

    public const GOLD_MAX_JUMP = 0.15;

    public function __construct(private readonly ExchangeRate $rates) {}

    /** Fetches the world gold price when the last one is older than the refresh interval. */
    public function refreshGold(bool $force = false): bool
    {
        $last = DB::table('market_quotes')->where('code', 'gold_usd_oz')->orderByDesc('id')->first();
        $every = max(1, (int) config('chatflex.market.gold_refresh_minutes', 10));
        if (! $force && $last && Carbon::parse($last->created_at)->greaterThan(now()->subMinutes($every))) {
            return false;
        }
        try {
            $response = Http::acceptJson()->connectTimeout(5)->timeout(10)->get((string) config('chatflex.market.gold_url'));
            $price = $response->successful() ? $response->json('price') : null;
        } catch (Throwable $exception) {
            Log::warning('Market: gold fetch failed.', ['error' => $exception::class]);

            return false;
        }
        if (! is_numeric($price) || $price < self::GOLD_MIN || $price > self::GOLD_MAX) {
            Log::warning('Market: gold reading rejected.', ['status' => $response->status()]);

            return false;
        }
        $milli = (int) round((float) $price * 1000);
        if ($last && abs($milli - (int) $last->value_milli) / max(1, (int) $last->value_milli) > self::GOLD_MAX_JUMP) {
            Log::warning('Market: gold jump held.', ['from' => (int) $last->value_milli, 'to' => $milli]);

            return false;
        }
        DB::table('market_quotes')->insert(['code' => 'gold_usd_oz', 'value_milli' => $milli, 'source' => 'gold-api', 'created_at' => now()]);
        DB::table('market_quotes')->where('created_at', '<', now()->subDays(40))->delete();

        return true;
    }

    /**
     * Current dinar value of each item in thousandths, or null when unknown.
     *
     * @return array<string, int|null>
     */
    public function values(): array
    {
        $dollar = $this->rates->current();
        $market = $dollar ? (int) ($dollar['market_milli'] ?? $dollar['rate_milli']) : null;
        $gold = DB::table('market_quotes')->where('code', 'gold_usd_oz')->orderByDesc('id')->value('value_milli');
        $values = ['usd' => $market];
        foreach (self::KARATS as $item => $karat) {
            $values[$item] = $market && $gold ? self::goldGram((int) $gold, $market, $karat) : null;
        }

        return $values;
    }

    /** Dinars (thousandths) for one gram of the given karat, from dollars per ounce and the dinar rate. */
    public static function goldGram(int $usdOunceMilli, int $lydMilli, int $karat): int
    {
        $premium = 1 + max(-50, min(100, (float) config('chatflex.market.gold_premium_percent', 0))) / 100;
        $gram = ($usdOunceMilli / 1000) / self::GRAMS_PER_OUNCE * ($karat / 24) * ($lydMilli / 1000) * $premium;

        // Rounded to the nearest quarter dinar, as shops quote.
        return (int) (round($gram * 4) * 250);
    }

    /** Everything the «سوق اليوم» screen shows. */
    public function snapshot(): array
    {
        $values = $this->values();
        $dollar = $this->rates->current();
        $bank = DB::table('lyd_rate_ticks')->where('kind', 'bank')->where('posted_at', '>', now()->subDays(2))->orderByDesc('posted_at')->first();
        $gold = DB::table('market_quotes')->where('code', 'gold_usd_oz')->orderByDesc('id')->first();
        $iso = fn ($time) => $time ? Carbon::parse($time)->toIso8601String() : null;

        return [
            'dollar' => [
                'cash' => $values['usd'] === null ? null : ExchangeRate::format($values['usd']),
                'bank' => $bank ? ExchangeRate::format((int) $bank->rate_milli) : null,
                'updated_at' => $dollar ? $iso($dollar['posted_at'] ?? $dollar['updated_at'] ?? null) : null,
                'week' => $this->dollarWeek(),
            ],
            'gold' => [
                'ounce_usd' => $gold ? round(((int) $gold->value_milli) / 1000, 2) : null,
                'grams' => array_map(fn ($item) => [
                    'item' => $item, 'karat' => self::KARATS[$item],
                    'price' => $values[$item] === null ? null : ExchangeRate::format($values[$item]),
                ], array_keys(self::KARATS)),
                'updated_at' => $gold ? $iso($gold->created_at) : null,
            ],
            'fuel' => array_map(fn ($row) => [
                'code' => $row['code'], 'name_ar' => $row['name_ar'], 'name_en' => $row['name_en'],
                'unit_ar' => $row['unit_ar'], 'unit_en' => $row['unit_en'], 'price' => ExchangeRate::format((int) $row['price_milli']),
            ], self::fuel()),
        ];
    }

    /**
     * The cash dollar at the end of each of the last seven days (Libya time), oldest first.
     *
     * @return list<array{day: string, rate: string}>
     */
    public function dollarWeek(): array
    {
        $rows = DB::table('lyd_rate_ticks')->where('kind', 'cash')->where('posted_at', '>', now()->subDays(7))
            ->orderBy('posted_at')->limit(5000)->get(['rate_milli', 'posted_at']);
        $days = [];
        foreach ($rows as $row) {
            $days[Carbon::parse($row->posted_at)->timezone('Africa/Tripoli')->toDateString()] = (int) $row->rate_milli;
        }

        return array_map(fn ($day, $milli) => ['day' => $day, 'rate' => ExchangeRate::format($milli)], array_keys($days), $days);
    }

    /** @return list<array{code: string, name_ar: string, name_en: string, unit_ar: string, unit_en: string, price_milli: int}> */
    public static function fuel(): array
    {
        return array_values(array_filter((array) config('chatflex.market.fuel', []), fn ($row) => (int) ($row['price_milli'] ?? 0) > 0));
    }

    /** Arabic name of an alert item, for notifications. */
    public static function itemName(string $item, string $locale = 'ar'): string
    {
        return match ($item) {
            'usd' => $locale === 'en' ? 'The dollar' : 'الدولار',
            default => $locale === 'en' ? 'Gold '.self::KARATS[$item].'K (gram)' : 'جرام الذهب عيار '.self::KARATS[$item],
        };
    }
}
