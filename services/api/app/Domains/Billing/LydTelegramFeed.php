<?php

namespace App\Domains\Billing;

use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Throwable;

/**
 * Reads the Libyan parallel-market dollar rate from public Telegram channels (the t.me/s/ web
 * preview, no bot or key) and applies the cash rate to plan prices. Ported from FaceCar.
 *
 * Guards that keep a bad post from changing prices: readings must be 3–40 dinars; transfer,
 * abroad, other-currency and gold lines are skipped; a bank reading more than 25% away from the
 * same post's cash reading is dropped; readings older than two days are ignored; a jump of more
 * than 8% is held and logged; and a page that cannot be parsed applies nothing.
 */
final class LydTelegramFeed
{
    public const DEFAULT_CHANNELS = 'dollar_ly,lydollar';

    public const MIN_RATE = 3.0;

    public const MAX_RATE = 40.0;

    public const MAX_JUMP = 0.08;

    public const BANK_CASH_GAP = 0.25;

    public const STALE_HOURS = 48;

    private const ABROAD = ['تركيا', 'اسطنبول', 'دبي', 'الامارات', 'الإمارات', 'الصين', 'مصر', 'تونس', 'السعودية', 'الاردن', 'الأردن', 'المغرب', 'الجزائر', 'اوروبا', 'أوروبا', 'امريكا', 'أمريكا', 'بريطانيا', 'لندن', 'ماليزيا'];

    private const OTHER_CURRENCIES = ['يورو', 'اليورو', 'euro', '€', 'جنيه', 'الجنيه', 'استرليني', 'الاسترليني', 'باوند', 'pound', '£', 'ليرة', 'الليرة', 'درهم', 'الدرهم', 'ريال', 'الريال', 'يوان', 'اليوان'];

    private const METALS = ['ذهب', 'الذهب', 'فضة', 'الفضة', 'فضه', 'الفضه', 'gold', 'silver', 'عيار'];

    public function __construct(private readonly ExchangeRate $rates) {}

    /** @return list<string> */
    public function channels(): array
    {
        $configured = DB::table('pricing_settings')->where('id', 1)->value('telegram_channels');
        $list = is_string($configured) && trim($configured) !== '' ? $configured : (string) config('chatflex.pricing.telegram_channels', self::DEFAULT_CHANNELS);

        return array_values(array_unique(array_filter(
            array_map(fn ($name) => ltrim(trim($name), '@'), explode(',', $list)),
            fn ($name) => preg_match('/^[A-Za-z0-9_]{4,64}$/', $name) === 1,
        )));
    }

    /**
     * Fetches every channel, stores the readings and applies the newest cash rate when it passes the guards.
     *
     * @return array{applied: bool, reason: string, readings: int, rate?: string}
     */
    public function run(): array
    {
        $cash = [];
        $count = 0;
        foreach ($this->channels() as $channel) {
            try {
                $response = Http::withHeaders(['User-Agent' => 'Mozilla/5.0'])->timeout(15)->get("https://t.me/s/{$channel}");
                if (! $response->successful()) {
                    Log::warning('LYD feed: channel unavailable.', ['channel' => $channel, 'status' => $response->status()]);

                    continue;
                }
                foreach (self::parsePage($response->body()) as $post) {
                    $readings = self::parseText($post['text']);
                    foreach ($readings as $kind => $rate) {
                        $count++;
                        DB::table('lyd_rate_ticks')->insertOrIgnore([
                            'kind' => $kind, 'rate_milli' => (int) round($rate * 1000), 'posted_at' => $post['posted_at'],
                            'channel' => $channel, 'post_id' => $post['id'], 'created_at' => now(),
                        ]);
                    }
                    if (isset($readings['cash'])) {
                        $cash[] = ['rate' => $readings['cash'], 'posted_at' => $post['posted_at'], 'ref' => "{$channel}/{$post['id']}"];
                    }
                }
            } catch (Throwable $exception) {
                Log::warning('LYD feed: channel failed.', ['channel' => $channel, 'error' => $exception::class]);
            }
        }
        DB::table('pricing_settings')->where('id', 1)->update(['feed_checked_at' => now()]);

        return $this->apply($cash) + ['readings' => $count];
    }

    /**
     * Applies the newest fresh cash reading across channels.
     *
     * @param  list<array{rate: float, posted_at: Carbon, ref: string}>  $readings
     * @return array{applied: bool, reason: string, rate?: string}
     */
    public function apply(array $readings): array
    {
        $fresh = array_filter($readings, fn ($reading) => $reading['posted_at']->greaterThan(now()->subHours(self::STALE_HOURS)));
        if ($fresh === []) {
            return ['applied' => false, 'reason' => 'no_fresh_reading'];
        }
        usort($fresh, fn ($a, $b) => $b['posted_at']->getTimestamp() <=> $a['posted_at']->getTimestamp());
        $newest = $fresh[0];
        $milli = (int) round($newest['rate'] * 1000);

        return DB::transaction(function () use ($newest, $milli) {
            DB::table('pricing_settings')->where('id', 1)->lockForUpdate()->first();
            $current = DB::table('exchange_rates')->orderByDesc('id')->first();
            $seen = DB::table('exchange_rates')->where('source_ref', $newest['ref'])->exists();
            if ($seen) {
                // Only a channel's correction of the post now in use is applied, and never over a manual rate.
                $isCorrection = $current && $current->source_ref === $newest['ref'] && (int) $current->market_milli !== $milli;
                if (! $isCorrection) {
                    return ['applied' => false, 'reason' => 'already_applied'];
                }
            } elseif ($current && $current->source === 'manual' && $newest['posted_at']->lessThanOrEqualTo(Carbon::parse($current->created_at))) {
                return ['applied' => false, 'reason' => 'older_than_manual'];
            }
            if ($current) {
                $market = (int) ($current->market_milli ?? $current->rate_milli);
                if ($market > 0 && abs($milli - $market) / $market > self::MAX_JUMP) {
                    Log::warning('LYD feed: jump held, not applied.', ['from' => $market, 'to' => $milli, 'ref' => $newest['ref']]);

                    return ['applied' => false, 'reason' => 'jump_held', 'rate' => ExchangeRate::format($milli)];
                }
            }
            $this->rates->recordMarket($milli, 'telegram', $newest['ref'], $newest['posted_at']);

            return ['applied' => true, 'reason' => 'applied', 'rate' => ExchangeRate::format($milli)];
        });
    }

    /**
     * Splits a t.me/s/ page into posts. Returns nothing when the markup is not recognised.
     *
     * @return list<array{id: int, posted_at: Carbon, text: string}>
     */
    public static function parsePage(string $html): array
    {
        $posts = [];
        $chunks = preg_split('/(?=<div[^>]+class="tgme_widget_message[ "][^>]*data-post=)/', $html) ?: [];
        foreach ($chunks as $chunk) {
            if (preg_match('/data-post="[^"\/]+\/(\d+)"/', $chunk, $id) !== 1
                || preg_match('/<div class="tgme_widget_message_text[^"]*"[^>]*>(.*?)<\/div>/s', $chunk, $text) !== 1
                || preg_match('/<time[^>]+datetime="([^"]+)"/', $chunk, $time) !== 1) {
                continue;
            }
            try {
                $postedAt = Carbon::parse($time[1]);
            } catch (Throwable) {
                continue;
            }
            $plain = preg_replace('/<br\s*\/?>/i', "\n", $text[1]) ?? '';
            $plain = html_entity_decode(strip_tags($plain), ENT_QUOTES | ENT_HTML5, 'UTF-8');
            $posts[] = ['id' => (int) $id[1], 'posted_at' => $postedAt, 'text' => $plain];
        }

        return $posts;
    }

    /**
     * Reads the cash and bank (cheque) dollar rates from one post.
     *
     * @return array{cash?: float, bank?: float}
     */
    public static function parseText(string $text): array
    {
        $text = preg_replace('/[\x{064B}-\x{065F}\x{0670}\x{0640}]/u', '', $text) ?? '';
        $text = strtr($text, ['٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9', '٫' => '.']);
        $found = [];
        foreach (preg_split('/\R/u', $text) ?: [] as $line) {
            $lower = mb_strtolower($line);
            if (preg_match('/=\s*(\d{1,2}(?:[.,]\d{1,4})?)/u', $lower, $number) !== 1) {
                continue;
            }
            $rate = (float) str_replace(',', '.', $number[1]);
            if ($rate < self::MIN_RATE || $rate > self::MAX_RATE) {
                continue;
            }
            if (preg_match('/حوال|تحويل/u', $lower) === 1 || self::hasWord($lower, self::ABROAD)
                || self::hasWord($lower, self::OTHER_CURRENCIES) || self::hasWord($lower, self::METALS)) {
                continue;
            }
            if (preg_match('/صك|شيك|cheque|بنك|مصرف|💳/u', $lower) === 1) {
                $found['bank'] ??= $rate;
            } elseif (preg_match('/دولار|usd|\$|💵|كاش|نقدي/u', $lower) === 1) {
                $found['cash'] ??= $rate;
            }
        }
        if (isset($found['bank'], $found['cash']) && abs($found['bank'] - $found['cash']) / $found['cash'] > self::BANK_CASH_GAP) {
            unset($found['bank']);
        }

        return $found;
    }

    /** @param list<string> $words */
    private static function hasWord(string $line, array $words): bool
    {
        foreach ($words as $word) {
            if (preg_match('/(?<![\p{L}\p{N}])'.preg_quote($word, '/').'(?![\p{L}\p{N}])/u', $line) === 1) {
                return true;
            }
        }

        return false;
    }
}
