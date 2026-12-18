<?php

namespace App\Domains\Billing;

use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Domains\Notifications\PushNotifier;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * Plan subscriptions and their message units, with an append-only ledger.
 *
 * Units are reserved when a message is admitted (in the same transaction that creates the
 * request key), and refunded if the assistant fails. Subscriptions ending soonest are used first.
 */
final class Wallet
{
    public const LYD_MINOR_UNIT = 1000;

    public function enforced(): bool
    {
        return (bool) config('chatflex.plans_enforced', false);
    }

    /** Grants a plan to a user. Must run inside a transaction. */
    public function grant(int $userId, object $plan, string $source, ?string $reference, ?int $createdBy): int
    {
        $now = now();
        $subscriptionId = DB::table('subscriptions')->insertGetId([
            'user_id' => $userId, 'plan_id' => $plan->id, 'starts_at' => $now,
            'ends_at' => $now->copy()->addDays((int) $plan->period_days),
            'units_granted' => $plan->message_units, 'units_remaining' => $plan->message_units,
            'voice_seconds_granted' => (int) ($plan->voice_minutes ?? 0) * 60, 'voice_seconds_remaining' => (int) ($plan->voice_minutes ?? 0) * 60,
            'images_granted' => (int) ($plan->image_count ?? 0), 'images_remaining' => (int) ($plan->image_count ?? 0),
            'price_minor' => $plan->price_minor, 'currency' => $plan->currency,
            'source' => $source, 'source_ref' => $reference, 'created_by' => $createdBy,
            'created_at' => $now, 'updated_at' => $now,
        ]);
        DB::table('ledger_entries')->insert([
            'user_id' => $userId, 'subscription_id' => $subscriptionId, 'kind' => 'grant',
            'units' => (int) $plan->message_units, 'reason' => mb_substr("plan:{$plan->code}:{$source}", 0, 120),
            'created_by' => $createdBy, 'created_at' => $now,
        ]);
        (new Referrals)->rewardIfDue($this, $userId, $source, $subscriptionId, (int) $plan->price_minor);
        app(PushNotifier::class)->notify($userId, $source === 'referral' ? [
            'ar' => ['وصلتك هدية 🎁', "صاحبك اشترك، وتفعّلتلك {$plan->message_units} رسالة هدية."],
            'en' => ['You got a gift 🎁', "Your friend subscribed: {$plan->message_units} gift messages are yours."],
        ] : [
            'ar' => ['تفعّلت باقتك 🎉', "باقة «{$plan->name_ar}» شغالة توا. يلا نحكوا!"],
            'en' => ['Your plan is active 🎉', "Your {$plan->name_en} plan is ready. Let's chat!"],
        ], ['screen' => 'wallet']);

        return $subscriptionId;
    }

    /**
     * Reserves one unit for a conversation request. Must run inside the admission transaction.
     * Returns the paid plan that covers the message, or null when the user is on the free tier.
     *
     * @return object{id: int, code: string, provider: ?string}|null
     *
     * @throws AiAdmissionDenied when plans are enforced and the user has no units left
     */
    public function reserve(int $userId, int $requestId): ?object
    {
        $subscription = DB::table('subscriptions')->where('user_id', $userId)
            ->where('ends_at', '>', now())->where('units_remaining', '>', 0)
            ->orderBy('ends_at')->orderBy('id')->lockForUpdate()->first();
        if (! $subscription) {
            if ($this->enforced()) {
                throw new AiAdmissionDenied('plan_required', 402);
            }

            return null;
        }
        $updated = DB::table('subscriptions')->where('id', $subscription->id)->where('units_remaining', '>', 0)
            ->decrement('units_remaining', 1, ['updated_at' => now()]);
        if ($updated !== 1) {
            throw new AiAdmissionDenied('plan_required', 402);
        }
        DB::table('ledger_entries')->insert([
            'user_id' => $userId, 'subscription_id' => $subscription->id, 'kind' => 'consume', 'units' => -1,
            'reason' => 'message', 'conversation_request_id' => $requestId, 'created_at' => now(),
        ]);

        return DB::table('plans')->where('id', $subscription->plan_id)->first(['id', 'code', 'provider']);
    }

    /** Returns a reserved unit when the assistant could not complete the request. */
    public function refund(int $requestId): void
    {
        DB::transaction(function () use ($requestId) {
            $reserved = DB::table('ledger_entries')->where('conversation_request_id', $requestId)->where('kind', 'consume')->first();
            if (! $reserved || ! $reserved->subscription_id) {
                return;
            }
            $inserted = DB::table('ledger_entries')->insertOrIgnore([
                'user_id' => $reserved->user_id, 'subscription_id' => $reserved->subscription_id, 'kind' => 'refund',
                'units' => 1, 'reason' => 'assistant_failed', 'conversation_request_id' => $requestId, 'created_at' => now(),
            ]);
            if ($inserted === 1) {
                DB::table('subscriptions')->where('id', $reserved->subscription_id)->increment('units_remaining', 1, ['updated_at' => now()]);
            }
        });
    }

    /** @return array<string, mixed> */
    public function summary(int $userId): array
    {
        $active = DB::table('subscriptions as s')->join('plans as p', 'p.id', '=', 's.plan_id')
            ->where('s.user_id', $userId)->where('s.ends_at', '>', now())->orderBy('s.ends_at')
            ->get(['s.id', 'p.code', 'p.name_ar', 'p.name_en', 's.ends_at', 's.units_granted', 's.units_remaining',
                's.voice_seconds_granted', 's.voice_seconds_remaining', 's.images_granted', 's.images_remaining']);

        return [
            'enforced' => $this->enforced(),
            'units_remaining' => (int) $active->sum('units_remaining'),
            'voice_minutes_remaining' => intdiv((int) $active->sum('voice_seconds_remaining'), 60),
            'images_remaining' => (int) $active->sum('images_remaining'),
            'subscriptions' => $active->map(fn ($row) => [
                'id' => (int) $row->id, 'plan_code' => $row->code, 'name_ar' => $row->name_ar, 'name_en' => $row->name_en,
                'ends_at' => Carbon::parse($row->ends_at)->toIso8601String(),
                'units_granted' => (int) $row->units_granted, 'units_remaining' => (int) $row->units_remaining,
                'voice_minutes_granted' => intdiv((int) $row->voice_seconds_granted, 60),
                'voice_minutes_remaining' => intdiv((int) $row->voice_seconds_remaining, 60),
                'images_granted' => (int) $row->images_granted, 'images_remaining' => (int) $row->images_remaining,
            ])->values()->all(),
        ];
    }

    /** Normalizes a typed card code (spaces, dashes, Arabic-Indic digits) to 16 ASCII digits. */
    public function normalizeCode(string $code): ?string
    {
        $digits = strtr($code, ['٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9',
            '۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']);
        $digits = preg_replace('/[\s\-]/u', '', $digits) ?? '';

        return preg_match('/^\d{16}$/', $digits) === 1 ? $digits : null;
    }

    public function hashCode(string $digits): string
    {
        return hash_hmac('sha256', $digits, (string) config('app.key'));
    }

    public function newCode(): string
    {
        $digits = '';
        for ($index = 0; $index < 16; $index++) {
            $digits .= (string) random_int(0, 9);
        }

        return $digits;
    }

    /** @return array<string, mixed> */
    public static function planShape(object $plan, bool $forOwner = false): array
    {
        return [
            'id' => (int) $plan->id, 'code' => $plan->code, 'name_ar' => $plan->name_ar, 'name_en' => $plan->name_en,
            'price_minor' => (int) $plan->price_minor, 'currency' => $plan->currency, 'minor_unit' => self::LYD_MINOR_UNIT,
            'period_days' => (int) $plan->period_days, 'message_units' => (int) $plan->message_units, 'active' => (bool) $plan->active,
            'voice_minutes' => (int) ($plan->voice_minutes ?? 0),
            'image_count' => (int) ($plan->image_count ?? 0),
            // What the dinar price is worth in dollars at today's rate, shown beside it in the app.
            'price_usd' => self::dollars($plan),
        ] + ($forOwner ? ['provider' => $plan->provider ?? null, 'price_usd_cents' => isset($plan->price_usd_cents) ? (int) $plan->price_usd_cents : null] : []);
    }

    private static function dollars(object $plan): ?float
    {
        if (isset($plan->price_usd_cents)) {
            return round((int) $plan->price_usd_cents / 100, 2);
        }
        $rateMilli = (int) (app(ExchangeRate::class)->current()['rate_milli'] ?? 0);

        return $rateMilli > 0 ? round((int) $plan->price_minor / $rateMilli, 2) : null;
    }
}
