<?php

namespace Tests\Feature;

use App\Domains\Billing\Referrals;
use App\Domains\Billing\Wallet;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class ReferralTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function pay(User $user, string $source): void
    {
        DB::table('plans')->insertOrIgnore(['code' => 'weekly', 'name_ar' => 'أسبوعية', 'name_en' => 'Weekly', 'price_minor' => 5500,
            'currency' => 'LYD', 'period_days' => 7, 'message_units' => 200, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        $plan = DB::table('plans')->where('code', 'weekly')->first();
        DB::transaction(fn () => app(Wallet::class)->grant($user->id, $plan, $source, null, null));
    }

    private function signedIn(User $user): static
    {
        $this->app['auth']->forgetGuards();

        return $this->withToken($user->createToken('test')->plainTextToken);
    }

    public function test_both_friends_get_the_gift_on_the_first_real_payment_only(): void
    {
        $inviter = User::factory()->create();
        $friend = User::factory()->create();
        $code = $this->signedIn($inviter)->getJson('/api/v1/referral')->assertOk()->assertJsonPath('data.invited', 0)
            ->assertJsonPath('data.gift_messages', 50)->json('data.code');
        $this->assertMatchesRegularExpression('/^CF[A-Z2-9]{6}$/', $code);
        $this->signedIn($inviter)->getJson('/api/v1/referral')->assertJsonPath('data.code', $code);

        $this->signedIn($friend)->postJson('/api/v1/referral', ['code' => strtolower($code)])->assertCreated()
            ->assertJsonPath('data.joined_with_code', true)->assertJsonPath('data.can_enter_code', false);
        $this->signedIn($friend)->postJson('/api/v1/referral', ['code' => $code])->assertUnprocessable()->assertJsonPath('code', 'referral_used');

        // An owner grant is not a payment.
        $this->pay($friend, 'admin');
        $this->assertDatabaseHas('referrals', ['referred_id' => $friend->id, 'status' => 'pending']);

        $this->pay($friend, 'lypay');
        $this->pay($friend, 'moamalat');
        $this->assertDatabaseHas('referrals', ['referred_id' => $friend->id, 'status' => 'rewarded']);
        $this->assertSame(1, DB::table('subscriptions')->where('user_id', $inviter->id)->where('source', 'referral')->count());
        $this->assertSame(1, DB::table('subscriptions')->where('user_id', $friend->id)->where('source', 'referral')->count());
        $this->signedIn($inviter)->getJson('/api/v1/referral')->assertJsonPath('data.invited', 1)->assertJsonPath('data.rewarded', 1);
        $this->signedIn($inviter)->getJson('/api/v1/billing/wallet')->assertJsonPath('data.units_remaining', 50);
    }

    public function test_codes_cannot_be_abused(): void
    {
        $inviter = User::factory()->create();
        $code = app(Referrals::class)->codeFor($inviter->id);
        $this->signedIn($inviter)->postJson('/api/v1/referral', ['code' => $code])->assertUnprocessable()->assertJsonPath('code', 'referral_self');
        $this->signedIn(User::factory()->create())->postJson('/api/v1/referral', ['code' => 'CFNOPE22'])->assertJsonPath('code', 'referral_unknown');

        $old = User::factory()->create(['created_at' => now()->subDays(30)]);
        $this->signedIn($old)->postJson('/api/v1/referral', ['code' => $code])->assertJsonPath('code', 'referral_closed');

        $payer = User::factory()->create();
        $this->pay($payer, 'card');
        $this->signedIn($payer)->postJson('/api/v1/referral', ['code' => $code])->assertJsonPath('code', 'referral_closed');

        // The gift plan is never sold or listed.
        $friend = User::factory()->create();
        $this->signedIn($friend)->postJson('/api/v1/referral', ['code' => $code])->assertCreated();
        $this->pay($friend, 'lypay');
        DB::table('plans')->where('code', Referrals::BONUS_PLAN)->update(['active' => true]);
        $this->getJson('/api/v1/billing/plans')->assertJsonMissing(['code' => Referrals::BONUS_PLAN]);
    }

    public function test_history_lists_plans_and_unfinished_payments(): void
    {
        $user = User::factory()->create();
        $this->pay($user, 'card');
        $plan = DB::table('plans')->where('code', 'weekly')->value('id');
        DB::table('lypay_requests')->insert(['reference' => 'LP1', 'user_id' => $user->id, 'plan_id' => $plan, 'amount_minor' => 5500,
            'receipt_path' => 'lypay/x', 'receipt_mime' => 'image/png', 'receipt_hash' => str_repeat('a', 64), 'status' => 'rejected',
            'reject_reason' => 'الإيصال مش واضح', 'created_at' => now()->addMinute(), 'updated_at' => now()]);
        $this->signedIn($user)->getJson('/api/v1/billing/history')->assertOk()->assertJsonCount(2, 'data')
            ->assertJsonPath('data.0.kind', 'transfer')->assertJsonPath('data.0.status', 'rejected')->assertJsonPath('data.0.note', 'الإيصال مش واضح')
            ->assertJsonPath('data.1.kind', 'plan')->assertJsonPath('data.1.source', 'card')->assertJsonPath('data.1.status', 'active');
    }
}
