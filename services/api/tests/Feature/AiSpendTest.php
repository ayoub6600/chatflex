<?php

namespace Tests\Feature;

use App\Domains\Ai\Usage\SpendMeter;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class AiSpendTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_deepseek_calls_are_priced_with_cache_and_off_peak(): void
    {
        // Wednesday 02:00 UTC is DeepSeek's peak; Saturday is off-peak (half price).
        Carbon::setTestNow('2026-12-16 02:00:00');
        SpendMeter::text('deepseek', 'deepseek-flash', 1_000_000, 1_000_000, 500_000);
        $this->assertSame(150_000 + 3_000 + 1_200_000, (int) \DB::table('ai_spend_daily')->value('cost_micros'));

        Carbon::setTestNow('2026-12-19 12:00:00');
        SpendMeter::text('deepseek', 'deepseek-flash', 0, 1_000_000);
        $this->assertSame(600_000, (int) \DB::table('ai_spend_daily')->where('day', '2026-12-19')->value('cost_micros'));
        Carbon::setTestNow();
    }

    public function test_console_shows_wallet_spend_and_pictures(): void
    {
        config(['chatflex.deepseek.api_key' => 'sk-test', 'chatflex.images.gemini' => true, 'chatflex.spend.gemini_monthly_budget_usd' => 0.1]);
        Http::fake(['api.deepseek.com/user/balance' => Http::response([
            'is_available' => true,
            'balance_infos' => [['currency' => 'USD', 'total_balance' => '0.80', 'granted_balance' => '0.00', 'topped_up_balance' => '0.80']],
        ])]);
        SpendMeter::text('deepseek', 'deepseek-flash', 1000, 500);
        SpendMeter::image('gemini', 'gemini-3.1-flash-image', 100, 1120);
        SpendMeter::image('pollinations', 'flux');
        SpendMeter::text('openrouter_free', 'some/free', 10, 10);

        $this->getJson('/admin/api/console/spend')->assertUnauthorized();
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->actingAs($owner, 'web');

        $this->getJson('/admin/api/console/spend')->assertOk()
            ->assertJsonPath('data.deepseek.balance.total', 0.8)
            ->assertJsonPath('data.deepseek.needs_top_up', true)
            ->assertJsonPath('data.deepseek.requests_today', 1)
            ->assertJsonPath('data.images.gemini_today', 1)
            ->assertJsonPath('data.images.gemini_today_usd', 0.0673)
            ->assertJsonPath('data.images.over_budget', false)
            ->assertJsonPath('data.images.pollinations_today', 1)
            ->assertJsonPath('data.others.0.provider', 'openrouter_free')
            ->assertJsonCount(14, 'data.daily')
            ->assertJsonPath('data.daily.13.images', 2);
    }
}
