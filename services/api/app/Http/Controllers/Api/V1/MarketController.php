<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Market\MarketPrices;
use App\Domains\Market\PriceAlerts;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

/** «سوق اليوم»: today's prices, and the customer's price alerts. */
class MarketController extends Controller
{
    public function show(MarketPrices $prices): JsonResponse
    {
        return response()->json(['data' => $prices->snapshot()]);
    }

    public function alerts(Request $request, PriceAlerts $alerts): JsonResponse
    {
        return response()->json(['data' => $alerts->forUser($request->user()->id)]);
    }

    /** Saves "tell me when <item> reaches <price>"; rising or falling is read from today's price. */
    public function store(Request $request, MarketPrices $prices): JsonResponse
    {
        $data = $request->validate([
            'item' => ['required', Rule::in(MarketPrices::ITEMS)],
            'threshold' => ['required', 'string', 'max:12'],
        ]);
        $threshold = self::parsePrice($data['threshold']);
        $current = $prices->values()[$data['item']] ?? null;
        if ($threshold === null) {
            throw ValidationException::withMessages(['threshold' => 'invalid_price']);
        }
        if ($current === null) {
            throw ValidationException::withMessages(['item' => 'price_unavailable']);
        }
        if ($threshold === $current) {
            throw ValidationException::withMessages(['threshold' => 'same_as_now']);
        }
        $userId = $request->user()->id;
        $id = DB::transaction(function () use ($userId, $data, $threshold, $current) {
            DB::table('users')->where('id', $userId)->lockForUpdate()->first();
            if (DB::table('price_alerts')->where('user_id', $userId)->count() >= PriceAlerts::MAX_PER_USER) {
                throw ValidationException::withMessages(['item' => 'too_many_alerts']);
            }

            return DB::table('price_alerts')->insertGetId([
                'user_id' => $userId, 'item' => $data['item'], 'direction' => $threshold > $current ? 'above' : 'below',
                'threshold_milli' => $threshold, 'created_at' => now(), 'updated_at' => now(),
            ]);
        });

        return response()->json(['data' => PriceAlerts::shape(DB::table('price_alerts')->find($id))], 201);
    }

    /** Turns a fired alert on again with the same price, choosing the direction from today's price. */
    public function rearm(Request $request, MarketPrices $prices, int $id): JsonResponse
    {
        $alert = DB::table('price_alerts')->where('user_id', $request->user()->id)->where('id', $id)->first();
        abort_if(! $alert, 404);
        $current = $prices->values()[$alert->item] ?? null;
        if ($current === null || $current === (int) $alert->threshold_milli) {
            throw ValidationException::withMessages(['item' => $current === null ? 'price_unavailable' : 'same_as_now']);
        }
        DB::table('price_alerts')->where('id', $id)->update([
            'direction' => (int) $alert->threshold_milli > $current ? 'above' : 'below',
            'triggered_at' => null, 'triggered_milli' => null, 'updated_at' => now(),
        ]);

        return response()->json(['data' => PriceAlerts::shape(DB::table('price_alerts')->find($id))]);
    }

    public function destroy(Request $request, int $id): JsonResponse
    {
        DB::table('price_alerts')->where('user_id', $request->user()->id)->where('id', $id)->delete();

        return response()->json(null, 204);
    }

    /** "12", "12.5", "١٢٫٥" or "1250" (gold) into thousandths; null when not a sensible price. */
    public static function parsePrice(string $typed): ?int
    {
        $text = strtr(trim($typed), ['٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9', '٫' => '.', ',' => '.']);
        if (preg_match('/^(\d{1,6})(?:\.(\d{1,3}))?$/', $text, $match) !== 1) {
            return null;
        }
        $milli = (int) $match[1] * 1000 + (int) str_pad($match[2] ?? '', 3, '0');

        return $milli >= 100 && $milli <= 999_999_000 ? $milli : null;
    }
}
