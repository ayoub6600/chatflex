<?php

namespace Tests\Feature;

use App\Domains\Billing\DefaultPlans;
use App\Domains\Billing\ExchangeRate;
use App\Domains\Billing\LydTelegramFeed;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class LydTelegramFeedTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_reads_cash_and_bank_and_skips_transfers_abroad_other_currencies_and_gold(): void
    {
        $text = "💵 الدولار كاش = ١١٫٠٥ دينار\n💳 صكوك المصرف = 9.20\nحوالة دبي = 10.80\nاليورو = 12.10\nتركيا الدولار = 11.30\nالذهب عيار 21 = 30\nالدولار = 2";

        $this->assertSame(['cash' => 11.05, 'bank' => 9.2], LydTelegramFeed::parseText($text));
        $this->assertSame(['cash' => 11.0], LydTelegramFeed::parseText("الدولار كاش = 11\nصك = 7"), 'bank more than 25% away is dropped');
        $this->assertSame([], LydTelegramFeed::parseText('سعر الدولار اليوم مستقر'));
        $this->assertSame(['cash' => 10.95], LydTelegramFeed::parseText('الدّولـــار نقدي = 10.95'));
    }

    public function test_parses_the_public_channel_page_and_fails_closed_on_unknown_markup(): void
    {
        $posts = LydTelegramFeed::parsePage($this->page('dollar_ly', [[501, '2026-12-04T01:30:00+00:00', 'الدولار كاش = 11.05<br/>صك = 9.20']]));

        $this->assertCount(1, $posts);
        $this->assertSame(501, $posts[0]['id']);
        $this->assertSame("الدولار كاش = 11.05\nصك = 9.20", $posts[0]['text']);
        $this->assertSame([], LydTelegramFeed::parsePage('<html><body>changed layout = 11</body></html>'));
    }

    public function test_newest_fresh_cash_rate_across_channels_reprices_plans_with_the_margin(): void
    {
        $this->travelTo(Carbon::parse('2026-12-04T02:00:00Z'));
        app(DefaultPlans::class)->install();
        DB::table('pricing_settings')->update(['margin_milli' => 250]);
        Http::fake([
            't.me/s/dollar_ly' => Http::response($this->page('dollar_ly', [[10, '2026-12-04T01:00:00+00:00', 'الدولار كاش = 10.90']])),
            't.me/s/lydollar' => Http::response($this->page('lydollar', [[20, '2026-12-04T01:40:00+00:00', '💵 كاش = 11.05'], [19, '2026-11-30T09:00:00+00:00', '💵 كاش = 9.00']])),
        ]);

        $result = app(LydTelegramFeed::class)->run();

        $this->assertTrue($result['applied']);
        $this->assertSame(3, DB::table('lyd_rate_ticks')->count());
        $current = app(ExchangeRate::class)->current();
        $this->assertSame([11300, 11050, 'telegram', 'lydollar/20'], [$current['rate_milli'], $current['market_milli'], $current['source'], $current['source_ref']]);
        // 0.50 USD × 11.30 = 5.65 → 6 dinars (rounded up to half a dinar).
        $this->assertSame(6000, (int) DB::table('plans')->where('code', 'weekly')->value('price_minor'));

        $this->assertSame('already_applied', app(LydTelegramFeed::class)->run()['reason']);
        $this->assertSame(1, DB::table('exchange_rates')->count());
        $this->assertNotNull(DB::table('pricing_settings')->value('feed_checked_at'));
    }

    public function test_jumps_stale_posts_and_corrections_over_a_manual_rate_are_held(): void
    {
        $this->travelTo(Carbon::parse('2026-12-04T02:00:00Z'));
        $feed = app(LydTelegramFeed::class);
        DB::transaction(fn () => app(ExchangeRate::class)->recordMarket(11000, 'telegram', 'dollar_ly/1', now()->subHour()));

        $this->assertSame('jump_held', $feed->apply([$this->reading(12.50, '2026-12-04T01:50:00Z', 'dollar_ly/2')])['reason']);
        $this->assertSame('no_fresh_reading', $feed->apply([$this->reading(11.10, '2026-12-01T01:50:00Z', 'dollar_ly/3')])['reason']);
        $this->assertTrue($feed->apply([$this->reading(11.20, '2026-12-04T01:00:00Z', 'dollar_ly/1')])['applied'], 'the channel corrected the post in use');

        DB::transaction(fn () => app(ExchangeRate::class)->record(11500, 'manual', null));
        $this->assertSame('older_than_manual', $feed->apply([$this->reading(11.30, '2026-12-04T01:55:00Z', 'dollar_ly/4')])['reason']);
        $this->assertSame('already_applied', $feed->apply([$this->reading(11.25, '2026-12-04T01:00:00Z', 'dollar_ly/1')])['reason']);

        $this->travel(5)->minutes();
        $this->assertTrue($feed->apply([$this->reading(11.40, '2026-12-04T02:04:00Z', 'dollar_ly/5')])['applied'], 'a new post replaces the manual rate');
        $this->assertSame(11400, app(ExchangeRate::class)->current()['rate_milli']);
    }

    public function test_owner_sets_margin_and_channels_and_refreshes(): void
    {
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->actingAs($owner, 'web');
        app(DefaultPlans::class)->install();
        $this->putJson('/admin/api/billing/exchange-rate', ['rate' => '11'])->assertOk();

        $this->putJson('/admin/api/billing/exchange-rate/settings', ['margin' => '0.5', 'channels' => '@dollar_ly, other_chan'])->assertOk()
            ->assertJsonPath('data.margin', '0.5')->assertJsonPath('data.current.rate', '11.5')->assertJsonPath('data.current.market', '11')
            ->assertJsonPath('data.channels', ['dollar_ly', 'other_chan']);
        $this->putJson('/admin/api/billing/exchange-rate/settings', ['margin' => '9'])->assertUnprocessable();

        Http::fake(['t.me/s/*' => Http::response('<html></html>')]);
        $this->postJson('/admin/api/billing/exchange-rate/refresh')->assertOk()->assertJsonPath('data.refresh.reason', 'no_fresh_reading');
        Http::assertSentCount(2);
    }

    /** @param list<array{0: int, 1: string, 2: string}> $posts */
    private function page(string $channel, array $posts): string
    {
        $html = '<html><body><section class="tgme_channel_history js-message_history">';
        foreach ($posts as [$id, $time, $text]) {
            $html .= '<div class="tgme_widget_message_wrap js-widget_message_wrap"><div class="tgme_widget_message text_not_supported_wrap js-widget_message" data-post="'.$channel.'/'.$id.'" data-view="x">'
                .'<div class="tgme_widget_message_bubble"><div class="tgme_widget_message_text js-message_text" dir="auto">'.$text.'</div>'
                .'<div class="tgme_widget_message_footer compact js-message_footer"><div class="tgme_widget_message_info short js-message_info">'
                .'<span class="tgme_widget_message_meta"><a class="tgme_widget_message_date" href="https://t.me/'.$channel.'/'.$id.'"><time datetime="'.$time.'" class="time">01:30</time></a></span>'
                .'</div></div></div></div></div>';
        }

        return $html.'</section></body></html>';
    }

    /** @return array{rate: float, posted_at: Carbon, ref: string} */
    private function reading(float $rate, string $at, string $ref): array
    {
        return ['rate' => $rate, 'posted_at' => Carbon::parse($at), 'ref' => $ref];
    }
}
