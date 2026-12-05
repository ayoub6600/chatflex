<?php

namespace Tests\Feature;

use App\Domains\Billing\Wallet;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Str;
use Tests\TestCase;

class OwnerConsoleTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_console_endpoints_require_an_admin_session(): void
    {
        $this->getJson('/admin/api/console/overview')->assertUnauthorized();
        $this->actingAs(User::factory()->create(), 'web');
        foreach (['overview', 'users', 'conversations', 'activity/requests', 'activity/audit', 'sales/subscriptions', 'sales/cards', 'system'] as $path) {
            $this->getJson("/admin/api/console/{$path}")->assertForbidden();
        }
    }

    public function test_overview_reports_live_counts(): void
    {
        $customer = User::factory()->unverified()->create();
        $this->conversation($customer, ['هلا', 'شن الجو؟']);
        $this->grant($customer, 100);
        $this->actingAs($this->owner(), 'web');

        $this->getJson('/admin/api/console/overview')->assertOk()
            ->assertJsonPath('data.users.total', 2)
            ->assertJsonPath('data.conversations.total', 1)
            ->assertJsonPath('data.conversations.messages_today', 2)
            ->assertJsonPath('data.billing.active_subscriptions', 1)
            ->assertJsonPath('data.billing.revenue_30d_minor', 15000)
            ->assertJsonCount(14, 'data.daily')
            ->assertJsonPath('data.daily.13.messages', 2);
    }

    public function test_users_are_searchable_filterable_and_show_their_wallet(): void
    {
        $ali = User::factory()->create(['name' => 'علي', 'email' => 'ali@example.test']);
        User::factory()->unverified()->create(['email' => 'sara@example.test']);
        $this->grant($ali, 50);
        $this->conversation($ali, ['سلام']);
        $this->actingAs($this->owner(), 'web');

        $this->getJson('/admin/api/console/users?search=ali@example')->assertOk()->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.email', 'ali@example.test')->assertJsonPath('data.0.units_remaining', 50)
            ->assertJsonPath('data.0.conversations_count', 1);
        $this->getJson('/admin/api/console/users?filter=unverified')->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.email', 'sara@example.test');
        $this->getJson('/admin/api/console/users?filter=subscribed')->assertOk()->assertJsonCount(1, 'data');
        $this->getJson('/admin/api/console/users?search=%25')->assertOk()->assertJsonCount(0, 'data');
        $this->getJson('/admin/api/console/users?per_page=5')->assertOk()->assertJsonPath('meta.total', 3);
        $this->getJson("/admin/api/console/users/{$ali->id}")->assertOk()
            ->assertJsonPath('data.wallet.units_remaining', 50)->assertJsonCount(1, 'data.subscriptions')
            ->assertJsonCount(1, 'data.conversations')->assertJsonPath('data.ledger.0.kind', 'grant');
        $this->getJson('/admin/api/console/users/999999')->assertNotFound();
    }

    public function test_suspended_customers_lose_api_access_and_cannot_sign_in(): void
    {
        $customer = User::factory()->create(['email' => 'blocked@example.test']);
        $token = $customer->createToken('phone')->plainTextToken;
        $owner = $this->owner();
        $this->actingAs($owner, 'web');

        $this->postJson("/admin/api/console/users/{$owner->id}/suspend", ['reason' => 'x'])->assertUnprocessable()->assertJsonPath('code', 'cannot_suspend_admin');
        $this->postJson("/admin/api/console/users/{$customer->id}/suspend", [])->assertUnprocessable();
        $this->postJson("/admin/api/console/users/{$customer->id}/suspend", ['reason' => 'إساءة'])->assertOk()->assertJsonPath('data.suspended', true);
        $this->assertSame(0, DB::table('personal_access_tokens')->count());
        Auth::forgetGuards();

        $this->withToken($token)->getJson('/api/v1/auth/me')->assertUnauthorized();
        $this->postJson('/api/v1/auth/login', ['email' => 'blocked@example.test', 'password' => 'password', 'device_name' => 'x'])
            ->assertForbidden()->assertJsonPath('code', 'account_suspended');

        $this->actingAs($owner, 'web');
        $this->postJson("/admin/api/console/users/{$customer->id}/unsuspend")->assertOk()->assertJsonPath('data.suspended', false);
        Auth::forgetGuards();
        $this->postJson('/api/v1/auth/login', ['email' => 'blocked@example.test', 'password' => 'password', 'device_name' => 'x'])->assertOk();
        $this->assertDatabaseHas('admin_audit_events', ['event' => 'user.suspended']);
    }

    public function test_owner_adjusts_units_cancels_plans_verifies_email_and_revokes_devices(): void
    {
        $customer = User::factory()->unverified()->create();
        $customer->createToken('a');
        $this->actingAs($this->owner(), 'web');

        $this->postJson("/admin/api/console/users/{$customer->id}/units", ['units' => 10, 'reason' => 'هدية'])
            ->assertUnprocessable()->assertJsonPath('code', 'no_active_subscription');
        $subscriptionId = $this->grant($customer, 20);
        $this->postJson("/admin/api/console/users/{$customer->id}/units", ['units' => 10, 'reason' => 'هدية'])->assertOk()->assertJsonPath('data.units_remaining', 30);
        $this->postJson("/admin/api/console/users/{$customer->id}/units", ['units' => -100, 'reason' => 'تصحيح'])->assertOk()->assertJsonPath('data.units_remaining', 0);
        $this->assertSame(-30, (int) DB::table('ledger_entries')->where('kind', 'adjust')->where('units', '<', 0)->value('units'));
        $this->postJson("/admin/api/console/users/{$customer->id}/units", ['units' => 0, 'reason' => 'x'])->assertUnprocessable();

        $this->postJson("/admin/api/console/users/{$customer->id}/units", ['units' => 5, 'reason' => 'x'])->assertOk();
        $this->postJson("/admin/api/console/users/{$customer->id}/subscriptions/{$subscriptionId}/cancel", ['reason' => 'استرجاع'])->assertOk()
            ->assertJsonPath('data.units_remaining', 0)->assertJsonCount(0, 'data.subscriptions');
        $this->postJson("/admin/api/console/users/{$customer->id}/subscriptions/{$subscriptionId}/cancel", ['reason' => 'مرة ثانية'])->assertUnprocessable();

        $this->postJson("/admin/api/console/users/{$customer->id}/verify-email")->assertOk()->assertJsonPath('data.verified', true);
        $this->postJson("/admin/api/console/users/{$customer->id}/revoke-sessions")->assertOk()->assertJsonPath('data.revoked', 1);
    }

    public function test_conversations_and_activity_logs_are_listed_and_viewing_is_audited(): void
    {
        $customer = User::factory()->create(['email' => 'c@example.test']);
        $conversationId = $this->conversation($customer, ['شني الأسعار؟']);
        DB::table('conversation_requests')->insert([
            'conversation_id' => $conversationId, 'request_key' => (string) Str::uuid(), 'content_hash' => str_repeat('a', 64),
            'status' => 'completed', 'provider' => 'deepseek', 'model_id' => 'deepseek-flash', 'input_tokens' => 12, 'output_tokens' => 30,
            'created_at' => now(), 'updated_at' => now(),
        ]);
        $this->actingAs($this->owner(), 'web');

        $this->getJson('/admin/api/console/conversations?search=c@example')->assertOk()->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.messages_count', 1)->assertJsonPath('data.0.user.email', 'c@example.test');
        $this->getJson("/admin/api/console/conversations/{$conversationId}")->assertOk()->assertJsonPath('data.messages.0.content', 'شني الأسعار؟');
        $this->assertDatabaseHas('admin_audit_events', ['event' => 'conversation.viewed']);

        $this->getJson('/admin/api/console/activity/requests?status=completed')->assertOk()->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.provider', 'deepseek')->assertJsonPath('summary.0.output_tokens', 30);
        $this->getJson('/admin/api/console/activity/requests?status=failed')->assertOk()->assertJsonCount(0, 'data');
        $this->getJson('/admin/api/console/activity/audit?event=conversation')->assertOk()->assertJsonPath('data.0.event', 'conversation.viewed');
    }

    public function test_sales_list_and_cards_can_be_voided(): void
    {
        $customer = User::factory()->create();
        $this->grant($customer, 10);
        $this->actingAs($this->owner(), 'web');
        $planId = DB::table('plans')->value('id');
        $codes = $this->postJson('/admin/api/billing/cards', ['plan_id' => $planId, 'count' => 3, 'batch' => 'shop-9'])->assertCreated()->json('data.codes');

        $this->getJson('/admin/api/console/sales/subscriptions?source=manual')->assertOk()->assertJsonCount(1, 'data')
            ->assertJsonPath('totals.all_minor', 15000);
        $cards = $this->getJson('/admin/api/console/sales/cards?batch=shop-9')->assertOk()->assertJsonCount(3, 'data')
            ->assertJsonPath('batches.0.unused', 3)->json('data');
        $this->postJson("/admin/api/console/sales/cards/{$cards[0]['id']}/void")->assertOk();
        $this->postJson("/admin/api/console/sales/cards/{$cards[0]['id']}/void")->assertUnprocessable();
        $this->postJson('/admin/api/console/sales/batches/void', ['batch' => 'shop-9'])->assertOk()->assertJsonPath('data.voided', 2);
        Auth::forgetGuards();

        $token = $customer->createToken('phone')->plainTextToken;
        foreach ($codes as $code) {
            $this->withToken($token)->postJson('/api/v1/billing/redeem', ['code' => $code])->assertUnprocessable();
        }
    }

    public function test_settings_show_status_without_secrets_and_owner_changes_password(): void
    {
        config(['chatflex.deepseek.api_key' => 'sk-secret-value']);
        $owner = $this->owner();
        $this->actingAs($owner, 'web');

        $this->getJson('/admin/api/console/system')->assertOk()->assertJsonPath('data.keys.deepseek', true)
            ->assertJsonPath('data.admins.0.email', $owner->email)->assertDontSee('sk-secret-value');
        $this->putJson('/admin/api/console/account/profile', ['name' => 'أيوب'])->assertOk()->assertJsonPath('data.name', 'أيوب');
        $this->putJson('/admin/api/console/account/password', ['current_password' => 'wrong', 'password' => 'a-new-long-password', 'password_confirmation' => 'a-new-long-password'])
            ->assertUnprocessable()->assertJsonValidationErrors('current_password');
        $this->putJson('/admin/api/console/account/password', ['current_password' => 'password', 'password' => 'short', 'password_confirmation' => 'short'])
            ->assertUnprocessable()->assertJsonValidationErrors('password');
        $this->putJson('/admin/api/console/account/password', ['current_password' => 'password', 'password' => 'a-new-long-password', 'password_confirmation' => 'a-new-long-password'])
            ->assertOk();
        $this->assertTrue(Hash::check('a-new-long-password', $owner->fresh()->password));
    }

    private function owner(): User
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => true])->save();

        return $user;
    }

    private function grant(User $user, int $units): int
    {
        $planId = DB::table('plans')->value('id') ?? DB::table('plans')->insertGetId([
            'code' => 'monthly', 'name_ar' => 'شهرية', 'name_en' => 'Monthly', 'price_minor' => 15000, 'currency' => 'LYD',
            'period_days' => 30, 'message_units' => $units, 'active' => true, 'created_at' => now(), 'updated_at' => now(),
        ]);
        $plan = DB::table('plans')->find($planId);
        $plan->message_units = $units;

        return DB::transaction(fn () => app(Wallet::class)->grant($user->id, $plan, 'manual', 'cash-1', null));
    }

    /** @param list<string> $messages */
    private function conversation(User $user, array $messages): int
    {
        $id = DB::table('conversations')->insertGetId(['user_id' => $user->id, 'title' => 'محادثة', 'created_at' => now(), 'updated_at' => now()]);
        foreach ($messages as $content) {
            DB::table('messages')->insert(['conversation_id' => $id, 'role' => 'user', 'content' => $content, 'created_at' => now(), 'updated_at' => now()]);
        }

        return $id;
    }
}
