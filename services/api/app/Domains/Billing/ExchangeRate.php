<?php

namespace App\Domains\Billing;

use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * The dinar-per-dollar rate the owner sells at (parallel market). Plans priced in US dollars
 * get their dinar price from it, so the owner's profit in dollars stays about the same when
 * the dinar moves. Rates are kept in thousandths (11.25 LYD = 11250) with full history.
 *
 * The rate used for prices is the market (cash) rate plus the owner's margin. The market rate
 * comes from Telegram channels every minute (LydTelegramFeed), or the owner types it by hand.
 */
final class ExchangeRate
{
    public const MIN_MILLI = 1000;

    public const MAX_MILLI = 100000;

    /** @return array<string, mixed>|null */
    public function current(): ?array
    {
        $row = DB::table('exchange_rates')->orderByDesc('id')->first();

        return $row ? self::shape($row) : null;
    }

    public function margin(): int
    {
        return (int) (DB::table('pricing_settings')->where('id', 1)->value('margin_milli') ?? 0);
    }

    /**
     * Records a market rate from a feed: the price rate is market plus margin. Must run inside a transaction.
     */
    public function recordMarket(int $marketMilli, string $source, ?string $sourceRef = null, ?\DateTimeInterface $postedAt = null): int
    {
        $margin = $this->margin();
        DB::table('exchange_rates')->insert([
            'rate_milli' => $marketMilli + $margin, 'market_milli' => $marketMilli, 'margin_milli' => $margin,
            'source' => mb_substr($source, 0, 24), 'source_ref' => $sourceRef, 'posted_at' => $postedAt, 'created_at' => now(),
        ]);

        return $this->reprice($marketMilli + $margin);
    }

    /** Changes the margin and re-applies it to the current market rate. Must run inside a transaction. */
    public function setMargin(int $marginMilli): int
    {
        DB::table('pricing_settings')->where('id', 1)->update(['margin_milli' => $marginMilli, 'updated_at' => now()]);
        $current = DB::table('exchange_rates')->orderByDesc('id')->first();
        if (! $current) {
            return 0;
        }
        $market = (int) ($current->market_milli ?? $current->rate_milli);

        return $this->recordMarket($market, $current->source, $current->source_ref, $current->posted_at ? Carbon::parse($current->posted_at) : null);
    }

    /** @return list<array<string, mixed>> */
    public function history(int $limit = 10): array
    {
        return DB::table('exchange_rates')->orderByDesc('id')->limit($limit)->get()->map(fn ($row) => self::shape($row))->all();
    }

    /**
     * Records the price rate the owner typed; the market rate is the typed rate minus the margin.
     * Must run inside a transaction.
     */
    public function record(int $rateMilli, string $source, ?int $createdBy): int
    {
        $margin = min($this->margin(), $rateMilli);
        DB::table('exchange_rates')->insert([
            'rate_milli' => $rateMilli, 'market_milli' => $rateMilli - $margin, 'margin_milli' => $margin,
            'source' => mb_substr($source, 0, 24), 'created_by' => $createdBy, 'created_at' => now(),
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

    /** Formats thousandths of a dinar without trailing zeros, e.g. 11250 → "11.25". */
    public static function format(int $milli): string
    {
        $fraction = rtrim(str_pad((string) ($milli % 1000), 3, '0', STR_PAD_LEFT), '0');

        return intdiv($milli, 1000).($fraction === '' ? '' : '.'.$fraction);
    }

    /** Parses the owner's margin such as "0.25" into thousandths, between 0 and 5 dinars. */
    public static function parseMargin(string $typed): ?int
    {
        $text = trim($typed);
        if ($text === '0' || $text === '٠') {
            return 0;
        }
        $normalized = strtr($text, ['٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9', '٫' => '.', ',' => '.']);
        if (preg_match('/^(\d)(?:\.(\d{1,3}))?$/', $normalized, $match) !== 1) {
            return null;
        }
        $milli = (int) $match[1] * 1000 + (int) str_pad($match[2] ?? '', 3, '0');

        return $milli <= 5000 ? $milli : null;
    }

    /** @return array<string, mixed> */
    private static function shape(object $row): array
    {
        $milli = (int) $row->rate_milli;
        $market = (int) ($row->market_milli ?? $milli);

        return [
            'rate_milli' => $milli, 'rate' => self::format($milli),
            'market_milli' => $market, 'market' => self::format($market), 'margin' => self::format((int) ($row->margin_milli ?? 0)),
            'source' => $row->source, 'source_ref' => $row->source_ref ?? null,
            'posted_at' => isset($row->posted_at) ? Carbon::parse($row->posted_at)->toIso8601String() : null,
            'updated_at' => Carbon::parse($row->created_at)->toIso8601String(),
        ];
    }
}
