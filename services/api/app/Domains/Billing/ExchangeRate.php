<?php

namespace App\Domains\Billing;

use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * The dinar-per-dollar rate the owner sells at (parallel market). Plans priced in US dollars
 * get their dinar price from it, so the owner's profit in dollars stays about the same when
 * the dinar moves. Rates are kept in thousandths (11.25 LYD = 11250) with full history.
 */
final class ExchangeRate
{
    public const MIN_MILLI = 1000;

    public const MAX_MILLI = 100000;

    /** @return array{rate_milli: int, rate: string, source: string, updated_at: string}|null */
    public function current(): ?array
    {
        $row = DB::table('exchange_rates')->orderByDesc('id')->first();

        return $row ? self::shape($row) : null;
    }

    /** @return list<array{rate_milli: int, rate: string, source: string, updated_at: string}> */
    public function history(int $limit = 10): array
    {
        return DB::table('exchange_rates')->orderByDesc('id')->limit($limit)->get()->map(fn ($row) => self::shape($row))->all();
    }

    /** Records a new rate and reprices every dollar-priced plan. Must run inside a transaction. */
    public function record(int $rateMilli, string $source, ?int $createdBy): int
    {
        DB::table('exchange_rates')->insert([
            'rate_milli' => $rateMilli, 'source' => mb_substr($source, 0, 24), 'created_by' => $createdBy, 'created_at' => now(),
        ]);

        return $this->reprice($rateMilli);
    }

    /** Sets each dollar-priced plan's dinar price from the rate. Returns how many plans changed. */
    public function reprice(?int $rateMilli = null): int
    {
        $rateMilli ??= $this->current()['rate_milli'] ?? null;
        if ($rateMilli === null) {
            return 0;
        }
        $changed = 0;
        foreach (DB::table('plans')->whereNotNull('price_usd_cents')->get(['id', 'price_minor', 'price_usd_cents']) as $plan) {
            $price = $this->dinarMinor((int) $plan->price_usd_cents, $rateMilli);
            if ($price !== (int) $plan->price_minor) {
                DB::table('plans')->where('id', $plan->id)->update(['price_minor' => $price, 'updated_at' => now()]);
                $changed++;
            }
        }

        return $changed;
    }

    /** Dollar cents to dinar thousandths, rounded up to the configured step (half a dinar by default). */
    public function dinarMinor(int $usdCents, int $rateMilli): int
    {
        $step = max(1, (int) config('chatflex.pricing.round_up_minor', 500));
        $exact = intdiv($usdCents * $rateMilli + 99, 100);

        return (int) (ceil($exact / $step) * $step);
    }

    /** Parses a typed rate such as "11", "11.25" or "١١٫٢٥" into thousandths, or null when out of range. */
    public static function parse(string $typed): ?int
    {
        $text = strtr(trim($typed), ['٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9', '٫' => '.', ',' => '.']);
        if (preg_match('/^(\d{1,3})(?:\.(\d{1,3}))?$/', $text, $match) !== 1) {
            return null;
        }
        $milli = (int) $match[1] * 1000 + (int) str_pad($match[2] ?? '', 3, '0');

        return $milli >= self::MIN_MILLI && $milli <= self::MAX_MILLI ? $milli : null;
    }

    /** @return array{rate_milli: int, rate: string, source: string, updated_at: string} */
    private static function shape(object $row): array
    {
        $milli = (int) $row->rate_milli;
        $fraction = rtrim(str_pad((string) ($milli % 1000), 3, '0', STR_PAD_LEFT), '0');

        return [
            'rate_milli' => $milli, 'rate' => intdiv($milli, 1000).($fraction === '' ? '' : '.'.$fraction),
            'source' => $row->source, 'updated_at' => Carbon::parse($row->created_at)->toIso8601String(),
        ];
    }
}
