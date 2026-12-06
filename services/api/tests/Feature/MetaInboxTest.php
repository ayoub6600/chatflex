<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class MetaInboxTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.links.geocode' => false,
            'chatflex.meta' => ['app_id' => '1707', 'app_secret' => 'app-secret', 'verify_token' => 'vt', 'graph_version' => 'v21.0'],
            'chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
    }

    private function postWebhook(array $payload, string $secret = 'app-secret')
    {
        $body = json_encode($payload);

        return $this->call('POST', '/api/v1/meta/webhook', [], [], [], [
            'CONTENT_TYPE' => 'application/json', 'HTTP_X_HUB_SIGNATURE_256' => 'sha256='.hash_hmac('sha256', $body, $secret),
        ], $body);
    }

    private function dm(string $object, string $to, string $text, string $mid): array
    {
        return ['object' => $object, 'entry' => [['id' => $to, 'messaging' => [
            ['sender' => ['id' => '7001'], 'recipient' => ['id' => $to], 'message' => ['mid' => $mid, 'text' => $text]],
        ]]]];
    }

    private function linkedShop(): array
    {
        $user = User::factory()->create();
        DB::table('meta_pages')->insert(['user_id' => $user->id, 'page_id' => '900', 'name' => 'محل النور', 'ig_id' => '1780',
            'ig_username' => 'alnoor', 'access_token' => Crypt::encryptString('page-token'), 'created_at' => now(), 'updated_at' => now()]);

        return [$user, $user->createToken('mobile')->plainTextToken];
    }

    public function test_a_merchant_logs_in_with_facebook_and_their_pages_are_linked_and_subscribed(): void
    {
        Http::fake([
            'graph.facebook.com/v21.0/oauth/access_token*' => Http::sequence()->push(['access_token' => 'short'])->push(['access_token' => 'long']),
            'graph.facebook.com/v21.0/me/accounts*' => Http::response(['data' => [['id' => '900', 'name' => 'محل النور', 'access_token' => 'page-token',
                'instagram_business_account' => ['id' => '1780', 'username' => 'alnoor']]]]),
            'graph.facebook.com/v21.0/900/subscribed_apps' => Http::response(['success' => true]),
        ]);
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;

        $this->withToken($token)->getJson('/api/v1/links')->assertJsonFragment(['app' => 'meta', 'status' => 'available']);
        $url = $this->withToken($token)->postJson('/api/v1/links/meta')->assertOk()->json('data.url');
        $this->assertStringContainsString('instagram_manage_messages', urldecode($url));
        parse_str((string) parse_url($url, PHP_URL_QUERY), $query);

        $this->get('/api/v1/links/meta/callback?code=abc&state='.urlencode($query['state']))->assertOk();
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/900/subscribed_apps') && $r['access_token'] === 'page-token');
        $page = DB::table('meta_pages')->where('user_id', $user->id)->first();
        $this->assertSame('1780', $page->ig_id);
        $this->assertNotSame('page-token', $page->access_token);
        $this->withToken($token)->getJson('/api/v1/links')->assertJsonFragment(['app' => 'meta', 'status' => 'linked', 'channels' => ['messenger', 'instagram']]);
    }

    public function test_messenger_and_instagram_messages_arrive_signed_and_replies_stay_in_the_free_window(): void
    {
        Http::fake([
            'graph.facebook.com/v21.0/7001*' => Http::response(['first_name' => 'سالم', 'last_name' => 'علي', 'name' => 'سالم علي']),
            'graph.facebook.com/v21.0/me/messages' => Http::response(['recipient_id' => '7001', 'message_id' => 'm_out1']),
        ]);
        [, $token] = $this->linkedShop();

        $this->postWebhook($this->dm('page', '900', 'كم السعر؟', 'm_1'), 'wrong')->assertStatus(401);
        $this->postWebhook($this->dm('page', '900', 'كم السعر؟', 'm_1'))->assertOk();
        $this->postWebhook($this->dm('page', '900', 'كم السعر؟', 'm_1'))->assertOk();
        $this->postWebhook($this->dm('instagram', '1780', 'متوفر؟', 'ig_1'))->assertOk();
        $this->assertSame(2, DB::table('meta_messages')->count());

        $this->withToken($token)->getJson('/api/v1/messenger/conversations')
            ->assertJsonCount(1, 'data')->assertJsonPath('data.0.name', 'سالم علي')->assertJsonPath('data.0.open', true);
        $this->withToken($token)->getJson('/api/v1/instagram/conversations/7001')->assertJsonPath('data.0.body', 'متوفر؟')->assertJsonPath('open', true);

        $this->withToken($token)->postJson('/api/v1/instagram/conversations/7001/text', ['text' => 'نعم متوفر'])->assertCreated();
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/me/messages') && $r['recipient']['id'] === '7001'
            && $r->hasHeader('Authorization', 'Bearer page-token'));

        $this->travel(25)->hours();
        $this->withToken($token)->postJson('/api/v1/messenger/conversations/7001/text', ['text' => 'عرض'])
            ->assertStatus(422)->assertJsonPath('code', 'window_closed');
        $this->get('/api/v1/meta/webhook?hub_mode=subscribe&hub_verify_token=vt&hub_challenge=7')->assertOk()->assertSee('7');
    }

    public function test_the_assistant_only_drafts_a_messenger_reply(): void
    {
        Http::fake([
            'graph.facebook.com/v21.0/7001*' => Http::response(['first_name' => 'سالم']),
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'هلا، السعر [السعر].']]]]),
        ]);
        [, $token] = $this->linkedShop();
        $this->postWebhook($this->dm('page', '900', 'كم السعر؟', 'm_1'))->assertOk();

        $this->withToken($token)->postJson('/api/v1/messenger/conversations/7001/suggest')->assertOk()->assertJsonPath('data.text', 'هلا، السعر [السعر].');
        Http::assertNotSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/me/messages'));
    }
}
