<?php

namespace App\Domains\Market;

use App\Domains\Billing\ExchangeRate;
use App\Domains\Notifications\PushNotifier;
use Illuminate\Support\Facades\DB;

/**
 * A customer's "tell me when the dollar reaches 12" alerts. The direction is set from today's
 * price when the alert is made (higher target = rises to it, lower = falls to it), so an alert
 * never fires the moment it is saved. Each alert fires once, then waits until the customer
 * turns it on again.
 */
final class PriceAlerts
{
    public const MAX_PER_USER = 10;

    public function __construct(private readonly MarketPrices $prices, private readonly PushNotifier $push) {}

    /** Sends every alert whose price has been reached. Returns how many fired. */
    public function check(): int
    {
        $values = $this->prices->values();
        $fired = 0;
        foreach ($values as $item => $value) {
            if ($value === null) {
                continue;
            }
            $due = DB::table('price_alerts')->whereNull('triggered_at')->where('item', $item)
                ->where(fn ($query) => $query
                    ->where(fn ($above) => $above->where('direction', 'above')->where('threshold_milli', '<=', $value))
                    ->orWhere(fn ($below) => $below->where('direction', 'below')->where('threshold_milli', '>=', $value)))
                ->limit(1000)->get(['id', 'user_id', 'direction', 'threshold_milli']);
            foreach ($due as $alert) {
                $claimed = DB::table('price_alerts')->where('id', $alert->id)->whereNull('triggered_at')
                    ->update(['triggered_at' => now(), 'triggered_milli' => $value, 'updated_at' => now()]);
                if ($claimed !== 1) {
                    continue;
                }
                $fired++;
                $price = ExchangeRate::format($value);
                $rose = $alert->direction === 'above';
                $this->push->notify((int) $alert->user_id, [
                    'ar' => [($rose ? '📈 ' : '📉 ').MarketPrices::itemName($item).' '.($rose ? 'طلع' : 'نزل'),
                        MarketPrices::itemName($item).' وصل '.$price.' دينار (حطيت تنبيه على '.ExchangeRate::format((int) $alert->threshold_milli).').'],
                    'en' => [($rose ? '📈 ' : '📉 ').MarketPrices::itemName($item, 'en').($rose ? ' is up' : ' is down'),
                        MarketPrices::itemName($item, 'en').' reached '.$price.' LYD (your alert: '.ExchangeRate::format((int) $alert->threshold_milli).').'],
                ], ['screen' => 'market']);
            }
        }

        return $fired;
    }

    /** @return list<array<string, mixed>> */
    public function forUser(int $userId): array
    {
        return DB::table('price_alerts')->where('user_id', $userId)->orderByDesc('id')->limit(self::MAX_PER_USER)->get()
            ->map(fn ($row) => self::shape($row))->all();
    }

    /** @return array<string, mixed> */
    public static function shape(object $row): array
    {
        return [
            'id' => (int) $row->id, 'item' => $row->item, 'direction' => $row->direction,
            'threshold' => ExchangeRate::format((int) $row->threshold_milli),
            'active' => $row->triggered_at === null,
            'triggered_at' => $row->triggered_at ? now()->parse($row->triggered_at)->toIso8601String() : null,
            'triggered_price' => $row->triggered_milli === null ? null : ExchangeRate::format((int) $row->triggered_milli),
        ];
    }
}
