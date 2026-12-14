<?php

namespace Tests\Feature;

use App\Domains\Ai\Tools\LibyanTools;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class LibyanToolsTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.tools.enabled' => true, 'chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key',
            'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
    }

    private function fakes(): void
    {
        Http::fake([
            'api.aladhan.com/*' => Http::response(['data' => ['timings' => ['Fajr' => '05:58', 'Sunrise' => '07:25', 'Dhuhr' => '12:20',
                'Asr' => '14:58', 'Maghrib' => '17:14', 'Isha' => '18:37', 'Midnight' => '00:20']]]),
            'api.open-meteo.com/*' => Http::response(['current' => ['temperature_2m' => 17.4, 'relative_humidity_2m' => 61, 'wind_speed_10m' => 12.2, 'weather_code' => 3],
                'daily' => ['temperature_2m_max' => [19.6, 21], 'temperature_2m_min' => [11.2, 12], 'precipitation_probability_max' => [40, 5], 'weather_code' => [61, 0]]]),
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'باهي 👌']]]]),
        ]);
    }

    public function test_dollar_prayer_and_weather_facts_reach_the_assistant(): void
    {
        $this->fakes();
        DB::table('exchange_rates')->insert(['rate_milli' => 11500, 'market_milli' => 11250, 'source' => 'manual', 'created_at' => now()]);
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'أدوات', 'request_key' => '0b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a21'])->json('data.id');

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'قداش الدولار؟ ووقتاش المغرب في بنغازي؟ وكيف الطقس؟', 'request_key' => '1b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a21',
        ])->assertCreated();

        Http::assertSent(fn (ClientRequest $request) => str_contains($request->url(), 'api.aladhan.com') && $request['method'] == 5
            && abs((float) $request['latitude'] - 32.1167) < .001);
        Http::assertSent(function (ClientRequest $request) {
            if (! str_contains($request->url(), 'openrouter.ai')) {
                return false;
            }
            $system = implode("\n", array_column(array_filter($request['messages'], fn ($m) => $m['role'] === 'system'), 'content'));

            return str_contains($system, '11.25 دينار') && str_contains($system, 'المغرب 17:14') && str_contains($system, 'الطقس في بنغازي توا: مغيّم، 17°');
        });
    }

    public function test_an_ordinary_message_or_tools_off_fetches_nothing(): void
    {
        $this->fakes();
        $tools = app(LibyanTools::class);
        $this->assertNull($tools->facts('اكتبلي قصيدة على البحر'));
        Http::assertNothingSent();

        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'أدوات', 'request_key' => '2b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a21'])->json('data.id');
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'كيف الطقس؟', 'request_key' => '3b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a21', 'tools' => false,
        ])->assertCreated();
        Http::assertNotSent(fn (ClientRequest $request) => str_contains($request->url(), 'open-meteo'));
    }

    public function test_the_city_defaults_to_tripoli(): void
    {
        $this->assertSame('طرابلس', LibyanTools::city('كيف الجو؟')[0]);
        $this->assertSame('مصراتة', LibyanTools::city('مواقيت الصلاة في مصراتة')[0]);
    }
}
