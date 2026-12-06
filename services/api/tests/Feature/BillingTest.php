<?php

namespace Tests\Feature;

use App\Domains\Billing\Wallet;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Tests\TestCase;

class BillingTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_only_admins_manage_plans_and_customers_see_only_active_plans(): void
    {
        $customer = User::factory()->create();
        $this->actingAs($customer, 'web')->postJson('/admin/api/billing/plans', $this->plan())->assertForbidden();
        Auth::forgetGuards();

        $this->actingAs($this->owner(), 'web');
        $id = $this->postJson('/admin/api/billing/plans', $this->plan())->assertCreated()
            ->assertJsonPath('data.price_minor', 15000)->assertJsonPath('data.currency', 'LYD')->assertJsonPath('data.minor_unit', 1000)
            ->json('data.id');
        $this->postJson('/admin/api/billing/plans', $this->plan(['name_ar' => 'نسخة']))->assertUnprocessable()->assertJsonValidationErrors('code');
        $this->postJson('/admin/api/billing/plans', $this->plan(['code' => 'draft', 'active' => false]))->assertCreated();
        $this->putJson("/admin/api/billing/plans/{$id}", $this->plan(['price_minor' => 20000]))->assertOk()->assertJsonPath('data.price_minor', 20000);

        $this->getJson('/api/v1/billing/plans')->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.code', 'monthly');
        $this->assertSame(2, DB::table('admin_audit_events')->where('event', 'billing.plan.created')->count());
    }

    public function test_cards_are_shown_once_stored_hashed_and_redeemed_once(): void
    {
        $this->actingAs($this->owner(), 'web');
        $planId = $this->postJson('/admin/api/billing/plans', $this->plan())->json('data.id');
        $codes = $this->postJson('/admin/api/billing/cards', ['plan_id' => $planId, 'count' => 3, 'batch' => 'shop-1'])
            ->assertCreated()->assertJsonCount(3, 'data.codes')->json('data.codes');
        $this->assertMatchesRegularExpression('/^\d{4}-\d{4}-\d{4}-\d{4}$/', $codes[0]);
        $digits = str_replace('-', '', $codes[0]);
        $this->assertDatabaseMissing('recharge_cards', ['code_hash' => hash('sha256', $digits)]);
        $this->getJson('/admin/api/billing/cards?batch=shop-1')->assertOk()->assertJsonPath('meta.unused', 3)
            ->assertJsonCount(3, 'data')->assertDontSee($digits);
        $this->assertStringNotContainsString($digits, (string) DB::table('admin_audit_events')->where('event', 'billing.cards.generated')->value('details'));
        Auth::forgetGuards();

        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $arabicDigits = strtr($codes[0], ['0' => '٠', '1' => '١', '2' => '٢', '3' => '٣', '4' => '٤', '5' => '٥', '6' => '٦', '7' => '٧', '8' => '٨', '9' => '٩']);
        $this->withToken($token)->postJson('/api/v1/billing/redeem', ['code' => $arabicDigits])->assertCreated()
            ->assertJsonPath('data.units_remaining', 100)->assertJsonPath('data.subscriptions.0.plan_code', 'monthly');
        $this->withToken($token)->postJson('/api/v1/billing/redeem', ['code' => $codes[0]])->assertUnprocessable()->assertJsonPath('code', 'card_unavailable');
        $this->withToken($token)->postJson('/api/v1/billing/redeem', ['code' => '1234'])->assertUnprocessable()->assertJsonPath('code', 'card_unavailable');
        $this->assertDatabaseHas('recharge_cards', ['code_last4' => substr($digits, -4), 'status' => 'redeemed']);
        $this->assertSame(1, DB::table('ledger_entries')->where('kind', 'grant')->count());
    }

    public function test_messages_reserve_units_oldest_expiry_first_and_replays_do_not_charge_twice(): void
    {
        [$user, $token, $conversation] = $this->customer();
        $this->grant($user, units: 2, days: 30, code: 'long');
        $this->grant($user, units: 1, days: 7, code: 'short');
        $payload = ['content' => 'مرحبا', 'request_key' => (string) Str::uuid()];

        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", $payload)->assertCreated();
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", $payload)->assertOk()->assertJsonPath('meta.replayed', true);

        $this->assertSame(0, (int) DB::table('subscriptions')->where('source_ref', 'short')->value('units_remaining'));
        $this->assertSame(2, (int) DB::table('subscriptions')->where('source_ref', 'long')->value('units_remaining'));
        $this->assertSame(1, DB::table('ledger_entries')->where('kind', 'consume')->count());
        $this->withToken($token)->getJson('/api/v1/billing/wallet')->assertOk()->assertJsonPath('data.units_remaining', 2)
            ->assertJsonPath('data.enforced', false);
    }

    public function test_enforced_plans_block_users_without_units_and_failures_refund_the_unit(): void
    {
        config(['chatflex.plans_enforced' => true]);
        [$user, $token, $conversation] = $this->customer();

        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'هلا', 'request_key' => (string) Str::uuid()])
            ->assertStatus(402)->assertJsonPath('code', 'plan_required');
        $this->assertDatabaseCount('conversation_requests', 0);

        $this->grant($user, units: 1, days: 30, code: 'one');
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test-key', 'chatflex.openrouter_free.attempts' => 1]);
        Http::fake(['openrouter.ai/*' => Http::sequence()->push(['error' => 'down'], 500)
            ->push(['choices' => [['message' => ['content' => 'أهلا']]]])]);
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'هلا', 'request_key' => (string) Str::uuid()])
            ->assertStatus(503);
        $this->assertSame(1, (int) DB::table('subscriptions')->value('units_remaining'));
        $this->assertSame(1, DB::table('ledger_entries')->where('kind', 'refund')->count());

        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'هلا', 'request_key' => (string) Str::uuid()])->assertCreated();
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'ثاني', 'request_key' => (string) Str::uuid()])
            ->assertStatus(402);
    }

    public function test_owner_can_grant_a_plan_manually_by_email_with_a_payment_reference(): void
    {
        $customer = User::factory()->create(['email' => 'zubon@example.test']);
        $this->actingAs($this->owner(), 'web');
        $planId = $this->postJson('/admin/api/billing/plans', $this->plan())->json('data.id');

        $this->postJson('/admin/api/billing/grants', ['email' => 'ZUBON@example.test', 'plan_id' => $planId, 'reference' => 'moamalat-778'])
            ->assertCreated()->assertJsonPath('data.units_remaining', 100);
        $this->postJson('/admin/api/billing/grants', ['email' => 'nobody@example.test', 'plan_id' => $planId, 'reference' => 'x'])
            ->assertUnprocessable()->assertJsonPath('code', 'user_not_found');
        $this->assertDatabaseHas('subscriptions', ['user_id' => $customer->id, 'source' => 'manual', 'source_ref' => 'moamalat-778']);
        $this->assertDatabaseHas('admin_audit_events', ['event' => 'billing.plan.granted']);
    }

    /** @param array<string, mixed> $overrides */
    private function plan(array $overrides = []): array
    {
        return array_replace(['code' => 'monthly', 'name_ar' => 'الباقة الشهرية', 'name_en' => 'Monthly',
            'price_minor' => 15000, 'period_days' => 30, 'message_units' => 100, 'active' => true], $overrides);
    }

    private function grant(User $user, int $units, int $days, string $code): void
    {
        $planId = DB::table('plans')->insertGetId(['code' => $code, 'name_ar' => $code, 'name_en' => $code, 'price_minor' => 1000,
            'currency' => 'LYD', 'period_days' => $days, 'message_units' => $units, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        DB::transaction(fn () => app(Wallet::class)->grant($user->id, DB::table('plans')->find($planId), 'manual', $code, null));
    }

    /** @return array{0: User, 1: string, 2: Conversation} */
    private function customer(): array
    {
        $user = User::factory()->create();

        return [$user, $user->createToken('mobile')->plainTextToken, Conversation::factory()->create(['user_id' => $user->id])];
    }

    private function owner(): User
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => true])->save();

        return $user;
    }
}
