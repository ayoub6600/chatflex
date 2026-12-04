<?php

namespace Tests\Feature;

use App\Domains\Billing\DefaultPlans;
use App\Domains\Billing\ExchangeRate;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class ExchangeRateTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_owner_sets_the_rate_and_dollar_plans_follow_it(): void
    {
        app(DefaultPlans::class)->install();
        $this->actingAs($this->owner(), 'web');

        $this->getJson('/admin/api/billing/exchange-rate')->assertOk()->assertJsonPath('data.current', null);
        $this->putJson('/admin/api/billing/exchange-rate', ['rate' => '١١'])->assertOk()
            ->assertJsonPath('data.current.rate', '11')->assertJsonPath('data.current.source', 'manual')->assertJsonPath('data.plans_repriced', 4);
        $this->assertSame([5500, 16500, 33000, 66000], $this->prices());

        $this->putJson('/admin/api/billing/exchange-rate', ['rate' => '12.3'])->assertOk()->assertJsonPath('data.current.rate', '12.3')
            ->assertJsonCount(2, 'data.history');
        // 0.50 USD × 12.3 = 6.15 LYD, rounded up to the next half dinar.
        $this->assertSame([6500, 18500, 37000, 74000], $this->prices());
        $this->getJson('/api/v1/billing/plans')->assertOk()->assertJsonPath('data.0.price_minor', 6500);
        $this->assertSame(2, DB::table('admin_audit_events')->where('event', 'billing.exchange_rate.updated')->count());

        $this->putJson('/admin/api/billing/exchange-rate', ['rate' => '0.5'])->assertUnprocessable();
        $this->putJson('/admin/api/billing/exchange-rate', ['rate' => 'abc'])->assertUnprocessable();
    }

    public function test_plans_without_a_dollar_price_keep_their_dinar_price(): void
    {
        $this->actingAs($this->owner(), 'web');
        $plan = ['code' => 'fixed', 'name_ar' => 'ثابتة', 'name_en' => 'Fixed', 'price_minor' => 7000, 'period_days' => 30,
            'message_units' => 100, 'active' => true];
        $this->postJson('/admin/api/billing/plans', $plan)->assertCreated();
        $this->putJson('/admin/api/billing/exchange-rate', ['rate' => '11'])->assertOk()->assertJsonPath('data.plans_repriced', 0);
        $this->assertSame(7000, (int) DB::table('plans')->where('code', 'fixed')->value('price_minor'));

        $this->postJson('/admin/api/billing/plans', ['code' => 'usd', 'price_usd_cents' => 199] + $plan)->assertCreated()
            ->assertJsonPath('data.price_minor', 22000)->assertJsonPath('data.price_usd_cents', 199);
    }

    public function test_customers_cannot_change_the_rate(): void
    {
        $this->actingAs(User::factory()->create(), 'web')->putJson('/admin/api/billing/exchange-rate', ['rate' => '11'])->assertForbidden();
        $this->assertSame(0, DB::table('exchange_rates')->count());
    }

    public function test_the_rate_migration_can_run_again_and_seeds_without_later_columns(): void
    {
        app(DefaultPlans::class)->install();
        $migration = require database_path('migrations/2026_12_04_150000_create_exchange_rates_and_dollar_plan_prices.php');
        $env = $this->app['env'];
        $this->app['env'] = 'production';
        try {
            // Production stopped half-way through this migration once: running it again must work.
            $migration->up();
            $migration->up();
        } finally {
            $this->app['env'] = $env;
        }
        $this->assertSame(1, DB::table('exchange_rates')->count());
        $this->assertSame(11000, (int) DB::table('exchange_rates')->value('rate_milli'));
        $this->assertSame([5500, 16500, 33000, 66000], $this->prices());
    }

    public function test_parse_and_rounding(): void
    {
        $this->assertSame(11250, ExchangeRate::parse('11,25'));
        $this->assertSame(10300, ExchangeRate::parse('10.3'));
        $this->assertNull(ExchangeRate::parse('101'));
        $this->assertSame(5500, app(ExchangeRate::class)->dinarMinor(50, 11000));
        $this->assertSame(500, app(ExchangeRate::class)->dinarMinor(1, 11000));
    }

    /** @return list<int> */
    private function prices(): array
    {
        return DB::table('plans')->orderBy('price_usd_cents')->pluck('price_minor')->map(fn ($price) => (int) $price)->all();
    }

    private function owner(): User
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => true])->save();

        return $user;
    }
}
