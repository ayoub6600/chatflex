<?php

namespace App\Http\Controllers;

use App\Domains\Billing\ExchangeRate;
use App\Domains\Billing\LydTelegramFeed;
use App\Domains\Billing\Wallet;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

/**
 * Owner console: plans priced in Libyan dinar, recharge card batches and manual plan grants.
 */
class AdminBillingController extends Controller
{
    public const TIER_PROVIDERS = ['deepseek', 'bedrock', 'openai', 'openrouter_free'];

    public function plans(): JsonResponse
    {
        return $this->noStore(['data' => DB::table('plans')->orderBy('price_minor')->orderBy('id')->get()
            ->map(fn ($plan) => Wallet::planShape($plan, true))]);
    }

    public function exchangeRate(ExchangeRate $rates, LydTelegramFeed $feed): JsonResponse
    {
        return $this->noStore(['data' => $this->rateState($rates, $feed)]);
    }

    /** Reads the Telegram channels now instead of waiting for the next minute. */
    public function refreshExchangeRate(ExchangeRate $rates, LydTelegramFeed $feed): JsonResponse
    {
        $result = $feed->run();

        return $this->noStore(['data' => $this->rateState($rates, $feed) + ['refresh' => $result]]);
    }

    /** The owner's margin on top of the market rate, and which Telegram channels to read. */
    public function updateRateSettings(Request $request, ExchangeRate $rates, LydTelegramFeed $feed): JsonResponse
    {
        $data = $request->validate([
            'margin' => ['required', 'string', 'max:10'],
            'channels' => ['sometimes', 'nullable', 'string', 'max:200', 'regex:/^[@A-Za-z0-9_,\s]*$/'],
        ]);
        $margin = ExchangeRate::parseMargin($data['margin']);
        if ($margin === null) {
            return $this->noStore(['message' => 'The margin must be between 0 and 5 dinars.', 'errors' => ['margin' => ['invalid']]], 422);
        }
        $changed = DB::transaction(function () use ($rates, $margin, $data, $request) {
            if ($request->has('channels')) {
                DB::table('pricing_settings')->where('id', 1)->update(['telegram_channels' => filled($data['channels']) ? trim($data['channels']) : null]);
            }
            $changed = $rates->setMargin($margin);
            $this->audit('billing.rate_settings.updated', ['margin_milli' => $margin, 'channels' => $data['channels'] ?? null, 'plans_repriced' => $changed]);

            return $changed;
        });

        return $this->noStore(['data' => $this->rateState($rates, $feed) + ['plans_repriced' => $changed]]);
    }

    /** @return array<string, mixed> */
    private function rateState(ExchangeRate $rates, LydTelegramFeed $feed): array
    {
        $settings = DB::table('pricing_settings')->where('id', 1)->first();

        return [
            'current' => $rates->current(), 'history' => $rates->history(),
            'margin' => ExchangeRate::format($rates->margin()), 'channels' => $feed->channels(),
            'feed_checked_at' => $settings?->feed_checked_at ? Carbon::parse($settings->feed_checked_at)->toIso8601String() : null,
            'latest_cash' => DB::table('lyd_rate_ticks')->where('kind', 'cash')->orderByDesc('posted_at')->limit(5)
                ->get(['rate_milli', 'channel', 'posted_at'])->map(fn ($tick) => [
                    'rate' => ExchangeRate::format((int) $tick->rate_milli), 'channel' => $tick->channel,
                    'posted_at' => Carbon::parse($tick->posted_at)->toIso8601String(),
                ])->all(),
        ];
    }

    /** The owner sets today's parallel-market rate; dollar-priced plans are repriced at once. */
    public function updateExchangeRate(Request $request, ExchangeRate $rates): JsonResponse
    {
        $data = $request->validate(['rate' => ['required', 'string', 'max:10']]);
        $milli = ExchangeRate::parse($data['rate']);
        if ($milli === null) {
            return $this->noStore(['message' => 'The rate must be between 1 and 100 dinars.', 'errors' => ['rate' => ['invalid']]], 422);
        }
        $changed = DB::transaction(function () use ($rates, $milli) {
            $changed = $rates->record($milli, 'manual', Auth::guard('web')->id());
            $this->audit('billing.exchange_rate.updated', ['rate_milli' => $milli, 'plans_repriced' => $changed]);

            return $changed;
        });

        return $this->noStore(['data' => $this->rateState($rates, app(LydTelegramFeed::class)) + ['plans_repriced' => $changed]]);
    }

    public function storePlan(Request $request): JsonResponse
    {
        $data = $this->validatePlan($request);
        $id = DB::transaction(function () use ($data) {
            $id = DB::table('plans')->insertGetId($data + ['currency' => 'LYD', 'created_at' => now(), 'updated_at' => now()]);
            app(ExchangeRate::class)->reprice();
            $this->audit('billing.plan.created', ['plan_id' => $id] + $data);

            return $id;
        });

        return $this->noStore(['data' => Wallet::planShape(DB::table('plans')->find($id), true)], 201);
    }

    public function updatePlan(Request $request, int $id): JsonResponse
    {
        abort_unless(DB::table('plans')->where('id', $id)->exists(), 404);
        $data = $this->validatePlan($request, $id);
        DB::transaction(function () use ($id, $data) {
            DB::table('plans')->where('id', $id)->update($data + ['updated_at' => now()]);
            app(ExchangeRate::class)->reprice();
            $this->audit('billing.plan.updated', ['plan_id' => $id] + $data);
        });

        return $this->noStore(['data' => Wallet::planShape(DB::table('plans')->find($id), true)]);
    }

    public function cards(Request $request): JsonResponse
    {
        $data = $request->validate(['batch' => ['sometimes', 'nullable', 'string', 'max:40']]);
        $query = DB::table('recharge_cards as c')->join('plans as p', 'p.id', '=', 'c.plan_id')->orderByDesc('c.id')->limit(200);
        if (filled($data['batch'] ?? null)) {
            $query->where('c.batch', $data['batch']);
        }
        $counts = DB::table('recharge_cards')->selectRaw('status, COUNT(*) AS total')->groupBy('status')->pluck('total', 'status');

        return $this->noStore([
            'data' => $query->get(['c.id', 'c.batch', 'c.code_last4', 'c.status', 'c.redeemed_at', 'p.code as plan_code']),
            'meta' => ['unused' => (int) ($counts['unused'] ?? 0), 'redeemed' => (int) ($counts['redeemed'] ?? 0)],
        ]);
    }

    /** Generates a batch of cards. Card numbers are returned once and stored only as keyed hashes. */
    public function generateCards(Request $request, Wallet $wallet): JsonResponse
    {
        $data = $request->validate([
            'plan_id' => ['required', 'integer', Rule::exists('plans', 'id')],
            'count' => ['required', 'integer', 'min:1', 'max:500'],
            'batch' => ['required', 'string', 'max:40', 'regex:/^[A-Za-z0-9_-]+$/'],
        ]);
        $ownerId = Auth::guard('web')->id();
        $codes = DB::transaction(function () use ($data, $wallet, $ownerId) {
            $codes = [];
            while (count($codes) < $data['count']) {
                $digits = $wallet->newCode();
                $inserted = DB::table('recharge_cards')->insertOrIgnore([
                    'plan_id' => $data['plan_id'], 'batch' => $data['batch'], 'code_hash' => $wallet->hashCode($digits),
                    'code_last4' => substr($digits, -4), 'status' => 'unused', 'created_by' => $ownerId,
                    'created_at' => now(), 'updated_at' => now(),
                ]);
                if ($inserted === 1) {
                    $codes[] = implode('-', str_split($digits, 4));
                }
            }
            $this->audit('billing.cards.generated', ['plan_id' => $data['plan_id'], 'batch' => $data['batch'], 'count' => $data['count']]);

            return $codes;
        });

        return $this->noStore(['data' => ['batch' => $data['batch'], 'codes' => $codes]], 201);
    }

    public function grant(Request $request, Wallet $wallet): JsonResponse
    {
        $data = $request->validate([
            'email' => ['required', 'email', 'max:255'],
            'plan_id' => ['required', 'integer', Rule::exists('plans', 'id')],
            'reference' => ['required', 'string', 'max:80'],
        ]);
        $user = DB::table('users')->where('email', mb_strtolower(trim($data['email'])))->first();
        if (! $user) {
            return $this->noStore(['code' => 'user_not_found'], 422);
        }
        $ownerId = Auth::guard('web')->id();
        DB::transaction(function () use ($wallet, $user, $data, $ownerId) {
            $plan = DB::table('plans')->where('id', $data['plan_id'])->first();
            $subscriptionId = $wallet->grant($user->id, $plan, 'manual', $data['reference'], $ownerId);
            $this->audit('billing.plan.granted', ['user_id' => $user->id, 'plan_id' => $plan->id, 'subscription_id' => $subscriptionId, 'reference' => $data['reference']]);
        });

        return $this->noStore(['data' => $wallet->summary($user->id)], 201);
    }

    /** @return array{code: string, name_ar: string, name_en: string, price_minor: int, period_days: int, message_units: int, active: bool, voice_minutes?: int, image_count?: int, provider?: ?string, price_usd_cents?: ?int} */
    private function validatePlan(Request $request, ?int $id = null): array
    {
        $data = $request->validate([
            'code' => ['required', 'string', 'max:40', 'regex:/^[a-z0-9_-]+$/', Rule::unique('plans', 'code')->ignore($id)],
            'name_ar' => ['required', 'string', 'max:80'],
            'name_en' => ['required', 'string', 'max:80'],
            'price_minor' => ['required', 'integer', 'min:0', 'max:100000000'],
            'period_days' => ['required', 'integer', 'min:1', 'max:366'],
            'message_units' => ['required', 'integer', 'min:1', 'max:1000000'],
            'active' => ['required', 'boolean'],
            'voice_minutes' => ['sometimes', 'integer', 'min:0', 'max:100000'],
            'image_count' => ['sometimes', 'integer', 'min:0', 'max:100000'],
            // When set, the dinar price follows the exchange rate instead of price_minor.
            'price_usd_cents' => ['sometimes', 'nullable', 'integer', 'min:1', 'max:10000000'],
            // Which AI answers this tier's customers; empty means the platform's active provider.
            'provider' => ['sometimes', 'nullable', Rule::in(self::TIER_PROVIDERS)],
        ]);
        $data['active'] = (bool) $data['active'];

        return $data;
    }

    /** @param array<string, mixed> $details */
    private function audit(string $event, array $details): void
    {
        DB::table('admin_audit_events')->insert([
            'user_id' => Auth::guard('web')->id(), 'event' => $event, 'details' => json_encode($details), 'created_at' => now(),
        ]);
    }

    /** @param array<string, mixed> $payload */
    private function noStore(array $payload, int $status = 200): JsonResponse
    {
        return response()->json($payload, $status)->header('Cache-Control', 'no-store');
    }
}
