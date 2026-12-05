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

    public function test_the_inviter_earns_one_percent_of_each_real_payment_for_three_months(): void
    {
        $inviter = User::factory()->create();
        $friend = User::factory()->create(['name' => 'سالم علي المصراتي']);
        $code = $this->signedIn($inviter)->getJson('/api/v1/referral')->assertOk()->assertJsonPath('data.invited', 0)
            ->assertJsonPath('data.percent', 1)->assertJsonPath('data.months', 3)->json('data.code');
        $this->assertMatchesRegularExpression('/^CF[A-Z2-9]{6}$/', $code);

        $this->signedIn($friend)->postJson('/api/v1/referral', ['code' => strtolower($code)])->assertCreated()
            ->assertJsonPath('data.joined_with_code', true)->assertJsonPath('data.can_enter_code', false);
        $this->signedIn($friend)->postJson('/api/v1/referral', ['code' => $code])->assertUnprocessable()->assertJsonPath('code', 'referral_used');

        // An owner grant is not a payment.
        $this->pay($friend, 'admin');
        $this->assertSame(0, DB::table('referral_earnings')->count());

        // Every real payment earns 1% (55 dirham of 5.500 dinars), no free messages.
        $this->pay($friend, 'lypay');
        $this->pay($friend, 'moamalat');
        $this->assertSame(0, DB::table('subscriptions')->where('user_id', $inviter->id)->count());
        $this->signedIn($inviter)->getJson('/api/v1/referral')->assertJsonPath('data.invited', 1)->assertJsonPath('data.rewarded', 1)
            ->assertJsonPath('data.earned_minor', 110)->assertJsonPath('data.pending_minor', 110)
            ->assertJsonPath('data.earnings.0.friend', 'سالم م.')->assertJsonPath('data.earnings.0.payments', 2)
            ->assertJsonPath('data.earnings.0.amount_minor', 110);

        // After three months nothing more is earned.
        $this->travel(4)->months();
        $this->pay($friend, 'card');
        $this->assertSame(2, DB::table('referral_earnings')->count());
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

        // A friend's earnings never come from the inviter's own payments.
        $this->assertSame(0, DB::table('referral_earnings')->count());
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
