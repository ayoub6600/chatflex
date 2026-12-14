<?php

namespace Tests\Feature;

use App\Domains\Ai\Tools\LibyanTools;
use App\Domains\Market\MarketPrices;
use App\Domains\Notifications\ApnsClient;
use App\Domains\Notifications\PushNotifier;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class MarketTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function dollar(int $milli): void
    {
        DB::table('exchange_rates')->insert(['rate_milli' => $milli, 'market_milli' => $milli, 'source' => 'telegram', 'posted_at' => now(), 'created_at' => now()]);
    }

    private function gold(float $ounce): void
    {
        DB::table('market_quotes')->insert(['code' => 'gold_usd_oz', 'value_milli' => (int) round($ounce * 1000), 'source' => 'test', 'created_at' => now()]);
    }

    public function test_snapshot_shows_dollar_gold_grams_and_fuel(): void
    {
        $this->dollar(11000);
        $this->gold(3110.34768);
        DB::table('lyd_rate_ticks')->insert(['kind' => 'bank', 'rate_milli' => 9200, 'posted_at' => now()->subHour(), 'channel' => 'dollar_ly', 'post_id' => 1, 'created_at' => now()]);

        $data = $this->getJson('/api/v1/market')->assertOk()->json('data');

        $this->assertSame('11', $data['dollar']['cash']);
        $this->assertSame('9.2', $data['dollar']['bank']);
        // 100 $/g × 11 LYD = 1100 for 24K; 21K = 962.5; 18K = 825.
        $this->assertSame(['1100', '962.5', '825'], array_column($data['gold']['grams'], 'price'));
        $this->assertSame(['petrol', 'diesel'], array_column($data['fuel'], 'code'));
        $this->assertSame('0.15', $data['fuel'][0]['price']);
    }

    public function test_gold_is_fetched_every_few_minutes_and_bad_readings_are_rejected(): void
    {
        Http::fakeSequence('api.gold-api.com/*')
            ->push(['price' => 2650.5])->push(['price' => 90])->push(['price' => 4000]);

        $this->assertTrue(app(MarketPrices::class)->refreshGold());
        $this->assertFalse(app(MarketPrices::class)->refreshGold(), 'not again within ten minutes');
        $this->travel(11)->minutes();
        $this->assertFalse(app(MarketPrices::class)->refreshGold(), 'out of range');
        $this->assertFalse(app(MarketPrices::class)->refreshGold(), 'jump of more than 15% is held');
        $this->assertSame([2650500], DB::table('market_quotes')->pluck('value_milli')->map(fn ($v) => (int) $v)->all());
    }

    public function test_alerts_pick_their_direction_fire_once_and_can_be_turned_on_again(): void
    {
        $sent = new \ArrayObject;
        $this->app->instance(PushNotifier::class, new class($sent) extends PushNotifier
        {
            public function __construct(private \ArrayObject $log)
            {
                parent::__construct(new ApnsClient);
            }

            public function notify(int $userId, array $text, array $data = []): void
            {
                $this->log[] = [$userId, $text['ar'][1], $data['screen']];
            }
        });
        Http::fake(['api.gold-api.com/*' => Http::response(['price' => 3110.34768])]);
        $this->dollar(11000);
        $user = User::factory()->create();
        $token = $user->createToken('t')->plainTextToken;

        $up = $this->withToken($token)->postJson('/api/v1/market/alerts', ['item' => 'usd', 'threshold' => '١١٫٥'])->assertCreated()->json('data');
        $this->assertSame(['above', '11.5', true], [$up['direction'], $up['threshold'], $up['active']]);
        $this->withToken($token)->postJson('/api/v1/market/alerts', ['item' => 'usd', 'threshold' => '10.5'])->assertCreated()->assertJsonPath('data.direction', 'below');
        $this->withToken($token)->postJson('/api/v1/market/alerts', ['item' => 'usd', 'threshold' => '11'])->assertUnprocessable();
        $this->withToken($token)->postJson('/api/v1/market/alerts', ['item' => 'silver', 'threshold' => '11'])->assertUnprocessable();

        $this->artisan('market:watch')->assertSuccessful();
        $this->assertCount(0, $sent, 'nothing reached yet');

        $this->dollar(11600);
        $this->artisan('market:watch')->assertSuccessful();
        $this->artisan('market:watch')->assertSuccessful();
        $this->assertCount(1, $sent, 'fires once');
        $this->assertSame([$user->id, 'الدولار وصل 11.6 دينار (حطيت تنبيه على 11.5).', 'market'], $sent[0]);

        $list = $this->withToken($token)->getJson('/api/v1/market/alerts')->assertOk()->json('data');
        $fired = collect($list)->firstWhere('id', $up['id']);
        $this->assertFalse($fired['active']);
        $this->assertSame('11.6', $fired['triggered_price']);

        $this->withToken($token)->postJson("/api/v1/market/alerts/{$up['id']}/rearm")->assertOk()->assertJsonPath('data.direction', 'below');

        $other = User::factory()->create()->createToken('t')->plainTextToken;
        $this->app['auth']->forgetGuards();
        $this->withToken($other)->deleteJson("/api/v1/market/alerts/{$up['id']}")->assertNoContent();
        $this->assertDatabaseHas('price_alerts', ['id' => $up['id']]);
        $this->app['auth']->forgetGuards();
        $this->withToken($token)->deleteJson("/api/v1/market/alerts/{$up['id']}")->assertNoContent();
        $this->assertDatabaseMissing('price_alerts', ['id' => $up['id']]);
    }

    public function test_chat_gets_gold_and_fuel_facts(): void
    {
        config(['chatflex.tools.enabled' => true]);
        $this->dollar(11000);
        $this->gold(3110.34768);

        $facts = app(LibyanTools::class)->facts('بكم الذهب والبنزين اليوم؟');

        $this->assertStringContainsString('عيار 21: 962.5 دينار', $facts);
        $this->assertStringContainsString('بنزين 0.15 دينار لكل لتر', $facts);
    }
}
