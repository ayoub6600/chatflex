<?php

namespace Tests\Feature;

use App\Domains\Plugins\Plugins;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class PluginsTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.links.geocode' => false, 'chatflex.plugins.google' => ['client_id' => 'gid', 'client_secret' => 'gsecret'],
            'chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
    }

    public function test_google_connects_through_oauth_and_canva_stays_soon_without_keys(): void
    {
        Http::fake([
            'oauth2.googleapis.com/token' => Http::response(['access_token' => 'g-access', 'refresh_token' => 'g-refresh', 'expires_in' => 3600]),
            'openidconnect.googleapis.com/*' => Http::response(['email' => 'ali@gmail.com']),
        ]);
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;

        $list = $this->withToken($token)->getJson('/api/v1/links')->assertOk()->json('data');
        $byApp = collect($list)->keyBy('app');
        $this->assertSame('available', $byApp['google']['status']);
        $this->assertSame('soon', $byApp['canva']['status']);

        $url = $this->withToken($token)->postJson('/api/v1/links/google')->assertOk()->json('data.url');
        $this->assertStringStartsWith('https://accounts.google.com/o/oauth2/v2/auth?', $url);
        parse_str(parse_url($url, PHP_URL_QUERY), $q);
        $this->assertSame('offline', $q['access_type']);

        $this->get('/api/v1/links/google/callback?code=abc&state='.urlencode($q['state']))->assertOk()->assertSee('تم الربط');
        $this->assertSame('g-refresh', Crypt::decryptString(DB::table('plugin_connections')->where('user_id', $user->id)->value('refresh_token')));
        $this->withToken($token)->getJson('/api/v1/links')->assertJsonFragment(['app' => 'google', 'status' => 'linked', 'account' => 'ali@gmail.com']);
        $this->get('/api/v1/links/google/callback?code=abc&state=forged')->assertStatus(400);
    }

    public function test_the_assistant_reads_the_calendar_and_adds_an_event_when_asked(): void
    {
        Http::fake([
            'www.googleapis.com/calendar/v3/calendars/primary/events?*' => Http::response(['items' => [['summary' => 'اجتماع الفريق', 'start' => ['dateTime' => '2026-12-07T09:00:00+02:00']]]]),
            'www.googleapis.com/calendar/v3/calendars/primary/events' => Http::response(['htmlLink' => 'https://calendar.google.com/e/1']),
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => "عندك اجتماع الفريق بكرة، وضفتلك موعد الطبيب.\n[[CAL_ADD 2026-12-08T10:00 | 30 | الطبيب]]"]]]]),
        ]);
        $user = User::factory()->create();
        DB::table('plugin_connections')->insert(['user_id' => $user->id, 'plugin' => 'google', 'account' => 'ali@gmail.com', 'access_token' => Crypt::encryptString('g-access'),
            'expires_at' => now()->addHour(), 'created_at' => now(), 'updated_at' => now()]);
        $token = $user->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'مواعيد', 'request_key' => '4b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a99'])->json('data.id');

        $reply = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'شن مواعيدي؟ وضيف موعد الطبيب بعد بكرة الساعة 10', 'request_key' => '5b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a99'])
            ->assertCreated()->json('data.1.content');

        $this->assertStringContainsString('ضفت «الطبيب» يوم 2026-12-08 الساعة 10:00', $reply);
        $this->assertStringNotContainsString('[[CAL_ADD', $reply);
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), 'openrouter.ai') && str_contains(implode("\n", array_column(array_filter($r['messages'], fn ($m) => $m['role'] === 'system'), 'content')), 'اجتماع الفريق'));
        Http::assertSent(fn (ClientRequest $r) => $r->method() === 'POST' && str_contains($r->url(), 'calendar/v3') && $r['start']['timeZone'] === 'Africa/Tripoli' && $r->hasHeader('Authorization', 'Bearer g-access'));
    }

    public function test_an_expired_token_is_refreshed_and_canva_uses_pkce(): void
    {
        config(['chatflex.plugins.canva' => ['client_id' => 'cid', 'client_secret' => 'csecret']]);
        Http::fake([
            'oauth2.googleapis.com/token' => Http::response(['access_token' => 'g-new', 'expires_in' => 3600]),
            'www.googleapis.com/drive/v3/files*' => Http::response(['files' => [['name' => 'عقد الإيجار', 'webViewLink' => 'https://drive.google.com/f/1']]]),
        ]);
        $user = User::factory()->create();
        DB::table('plugin_connections')->insert(['user_id' => $user->id, 'plugin' => 'google', 'access_token' => Crypt::encryptString('g-old'),
            'refresh_token' => Crypt::encryptString('g-refresh'), 'expires_at' => now()->subMinute(), 'created_at' => now(), 'updated_at' => now()]);

        $files = app(Plugins::class)->files($user, 'عقد');
        $this->assertStringContainsString('[عقد الإيجار](https://drive.google.com/f/1)', $files);
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), 'drive/v3') && $r->hasHeader('Authorization', 'Bearer g-new'));

        $url = app(Plugins::class)->authorizeLinks($user, 'canva')['url'];
        $this->assertStringContainsString('code_challenge_method=s256', $url);
    }
}
