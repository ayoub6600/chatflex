<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Billing\Referrals;
use App\Domains\Billing\Wallet;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

class BillingController extends Controller
{
    public function plans(): JsonResponse
    {
        return response()->json(['data' => DB::table('plans')->where('active', true)->where('code', '!=', Referrals::BONUS_PLAN)->orderBy('price_minor')->get()
            ->map(fn ($plan) => Wallet::planShape($plan))]);
    }

    public function wallet(Request $request, Wallet $wallet): JsonResponse
    {
        return response()->json(['data' => $wallet->summary($request->user()->id)])->header('Cache-Control', 'no-store');
    }

    /** Everything the customer paid or tried to pay, newest first. */
    public function history(Request $request): JsonResponse
    {
        $userId = $request->user()->id;
        $plans = DB::table('subscriptions as s')->join('plans as p', 'p.id', '=', 's.plan_id')->where('s.user_id', $userId)
            ->orderByDesc('s.id')->limit(50)
            ->get(['s.id', 's.source', 's.price_minor', 's.currency', 's.created_at', 's.ends_at', 'p.name_ar', 'p.name_en'])
            ->map(fn ($row) => [
                'kind' => 'plan', 'id' => 'plan-'.$row->id, 'source' => $row->source, 'name_ar' => $row->name_ar, 'name_en' => $row->name_en,
                'amount_minor' => (int) $row->price_minor, 'currency' => $row->currency,
                'status' => Carbon::parse($row->ends_at)->isFuture() ? 'active' : 'ended',
                'at' => Carbon::parse($row->created_at)->toIso8601String(),
            ]);
        $cards = DB::table('card_payments as c')->join('plans as p', 'p.id', '=', 'c.plan_id')->where('c.user_id', $userId)
            ->where('c.status', '!=', 'paid')->orderByDesc('c.created_at')->limit(20)
            ->get(['c.id', 'c.status', 'c.amount_minor', 'c.currency', 'c.created_at', 'p.name_ar', 'p.name_en'])
            ->map(fn ($row) => [
                'kind' => 'card', 'id' => 'card-'.$row->id, 'source' => 'moamalat', 'name_ar' => $row->name_ar, 'name_en' => $row->name_en,
                'amount_minor' => (int) $row->amount_minor, 'currency' => $row->currency, 'status' => $row->status,
                'at' => Carbon::parse($row->created_at)->toIso8601String(),
            ]);
        $transfers = DB::table('lypay_requests as l')->join('plans as p', 'p.id', '=', 'l.plan_id')->where('l.user_id', $userId)
            ->where('l.status', '!=', 'approved')->orderByDesc('l.id')->limit(20)
            ->get(['l.id', 'l.status', 'l.amount_minor', 'l.reject_reason', 'l.created_at', 'p.name_ar', 'p.name_en'])
            ->map(fn ($row) => [
                'kind' => 'transfer', 'id' => 'transfer-'.$row->id, 'source' => 'lypay', 'name_ar' => $row->name_ar, 'name_en' => $row->name_en,
                'amount_minor' => (int) $row->amount_minor, 'currency' => 'LYD', 'status' => $row->status, 'note' => $row->reject_reason,
                'at' => Carbon::parse($row->created_at)->toIso8601String(),
            ]);

        return response()->json(['data' => $plans->concat($cards)->concat($transfers)->sortByDesc('at')->values()->take(50)->all()])
            ->header('Cache-Control', 'no-store');
    }

    /**
     * Where the messages went: what is left of the plans, use per day and per kind (last 30 days),
     * and the latest movements. The app shows it behind the animated balance.
     */
    public function ledger(Request $request, Wallet $wallet): JsonResponse
    {
        $userId = $request->user()->id;
        $summary = $wallet->summary($userId);
        $since = now()->subDays(30);
        $rows = DB::table('ledger_entries')->where('user_id', $userId)->where('created_at', '>=', $since)
            ->orderBy('id')->get(['kind', 'units', 'reason', 'created_at']);
        $today = now()->startOfDay();
        $days = [];
        for ($i = 6; $i >= 0; $i--) {
            $days[$today->copy()->subDays($i)->toDateString()] = 0;
        }
        $byKind = [];
        $usedToday = 0;
        $usedMonth = 0;
        foreach ($rows as $row) {
            if (! in_array($row->kind, ['consume', 'refund'], true)) {
                continue;
            }
            $used = -(int) $row->units;
            $at = Carbon::parse($row->created_at);
            $usedMonth += $used;
            if ($at->gte($today)) {
                $usedToday += $used;
            }
            $day = $at->toDateString();
            if (array_key_exists($day, $days)) {
                $days[$day] += $used;
            }
            if ($row->kind === 'consume') {
                $key = self::reasonKey((string) $row->reason);
                $byKind[$key] = ($byKind[$key] ?? 0) + $used;
            } else {
                $byKind['refund'] = ($byKind['refund'] ?? 0) + $used;
            }
        }
        arsort($byKind);
        $entries = DB::table('ledger_entries as l')->leftJoin('subscriptions as s', 's.id', '=', 'l.subscription_id')
            ->leftJoin('plans as p', 'p.id', '=', 's.plan_id')->where('l.user_id', $userId)->orderByDesc('l.id')->limit(40)
            ->get(['l.id', 'l.kind', 'l.units', 'l.reason', 'l.created_at', 'p.name_ar', 'p.name_en'])
            ->map(fn ($row) => [
                'id' => (int) $row->id, 'kind' => (string) $row->kind, 'units' => (int) $row->units,
                'reason' => self::reasonKey((string) $row->reason), 'plan_ar' => $row->name_ar, 'plan_en' => $row->name_en,
                'at' => Carbon::parse($row->created_at)->toIso8601String(),
            ])->all();

        return response()->json(['data' => [
            'units_remaining' => $summary['units_remaining'],
            'units_granted' => (int) collect($summary['subscriptions'])->sum('units_granted'),
            'voice_minutes_remaining' => $summary['voice_minutes_remaining'],
            'images_remaining' => $summary['images_remaining'],
            'subscriptions' => $summary['subscriptions'],
            'used_today' => max(0, $usedToday), 'used_30_days' => max(0, $usedMonth),
            'days' => collect($days)->map(fn ($used, $day) => ['day' => $day, 'used' => max(0, $used)])->values()->all(),
            'by_kind' => collect($byKind)->map(fn ($units, $kind) => ['kind' => $kind, 'units' => $units])->values()->all(),
            'entries' => $entries,
        ]])->header('Cache-Control', 'no-store');
    }

    /** A short key the app can name; owner notes and plan sources stay on the server. */
    private static function reasonKey(string $reason): string
    {
        return match (true) {
            str_starts_with($reason, 'plan:') => str_ends_with($reason, ':referral') ? 'gift' : 'plan',
            str_starts_with($reason, 'owner:') => 'owner',
            in_array($reason, ['message', 'shop_assistant', 'whatsapp_template', 'assistant_failed', 'card'], true) => $reason,
            str_contains($reason, 'study') => 'study',
            str_contains($reason, 'image') || str_contains($reason, 'picture') => 'image',
            str_contains($reason, 'file') => 'file',
            default => 'other',
        };
    }

    public function redeem(Request $request, Wallet $wallet): JsonResponse
    {
        $data = $request->validate(['code' => ['required', 'string', 'max:40']]);
        $digits = $wallet->normalizeCode($data['code']);
        if ($digits === null) {
            return $this->unavailable();
        }
        $userId = $request->user()->id;
        $subscriptionId = DB::transaction(function () use ($wallet, $digits, $userId) {
            $card = DB::table('recharge_cards')->where('code_hash', $wallet->hashCode($digits))->lockForUpdate()->first();
            if (! $card || $card->status !== 'unused') {
                return null;
            }
            $plan = DB::table('plans')->where('id', $card->plan_id)->first();
            $subscriptionId = $wallet->grant($userId, $plan, 'card', 'card:'.$card->id, null);
            DB::table('recharge_cards')->where('id', $card->id)->update([
                'status' => 'redeemed', 'redeemed_by' => $userId, 'redeemed_at' => now(),
                'subscription_id' => $subscriptionId, 'updated_at' => now(),
            ]);

            return $subscriptionId;
        });
        if ($subscriptionId === null) {
            return $this->unavailable();
        }

        return response()->json(['data' => $wallet->summary($userId)], 201)->header('Cache-Control', 'no-store');
    }

    private function unavailable(): JsonResponse
    {
        return response()->json(['code' => 'card_unavailable', 'message' => 'This card number is not valid or was already used.'], 422)
            ->header('Cache-Control', 'no-store');
    }
}
