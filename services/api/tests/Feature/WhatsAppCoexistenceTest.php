<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class WhatsAppCoexistenceTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.whatsapp' => ['waba_id' => '111', 'token' => 'platform-token', 'app_secret' => 'app-secret', 'verify_token' => 'vt',
            'graph_version' => 'v21.0', 'app_id' => '900', 'signup_config_id' => 'cfg-1', 'template_units' => 10]]);
    }

    private function stateFor(User $user): string
    {
        $this->withToken($user->createToken('mobile')->plainTextToken)->getJson('/api/v1/links')
            ->assertJsonFragment(['app' => 'whatsapp', 'status' => 'available', 'coexist' => true]);
        $url = $this->withToken($user->createToken('mobile')->plainTextToken)->postJson('/api/v1/links/whatsapp')->assertOk()->json('data.url');
        parse_str((string) parse_url($url, PHP_URL_QUERY), $query);

        return $query['state'];
    }

    private function fakeMeta(): void
    {
        Http::fake([
            'graph.facebook.com/v21.0/oauth/access_token*' => Http::response(['access_token' => 'biz-token']),
            'graph.facebook.com/v21.0/debug_token*' => Http::response(['data' => ['granular_scopes' => [
                ['scope' => 'whatsapp_business_messaging', 'target_ids' => ['77700']], ['scope' => 'whatsapp_business_management', 'target_ids' => ['77700']]]]]),
            'graph.facebook.com/v21.0/77700/phone_numbers*' => Http::response(['data' => [['id' => '88800', 'display_phone_number' => '+20 100 000 0000', 'verified_name' => 'تاكسيستا']]]),
            'graph.facebook.com/v21.0/88800?*' => Http::response(['id' => '88800', 'display_phone_number' => '+20 100 000 0000', 'verified_name' => 'تاكسيستا']),
            'graph.facebook.com/v21.0/77700/subscribed_apps' => Http::response(['success' => true]),
            'graph.facebook.com/v21.0/88800/smb_app_data' => Http::response(['success' => true]),
            'graph.facebook.com/v21.0/88800/messages' => Http::sequence()->push(['messages' => [['id' => 'wamid.OUT1']]])->push(['messages' => [['id' => 'wamid.OUT2']]]),
        ]);
    }

    private function postWebhook(array $payload)
    {
        $body = json_encode($payload);

        return $this->call('POST', '/api/v1/whatsapp/webhook', [], [], [], [
            'CONTENT_TYPE' => 'application/json', 'HTTP_X_HUB_SIGNATURE_256' => 'sha256='.hash_hmac('sha256', $body, 'app-secret'),
        ], $body);
    }

    private function linked(): User
    {
        $this->fakeMeta();
        $user = User::factory()->create();
        $this->postJson('/api/v1/whatsapp/connect', ['state' => $this->stateFor($user), 'code' => 'meta-code', 'waba_id' => '77700', 'phone_number_id' => '88800'])
            ->assertOk()->assertJsonPath('data.status', 'linked')->assertJsonPath('data.mode', 'coexist');

        return $user;
    }

    public function test_the_signup_page_opens_metas_embedded_signup_for_the_business_app(): void
    {
        $user = User::factory()->create();

        $this->get('/whatsapp/connect?state='.urlencode($this->stateFor($user)))->assertOk()
            ->assertSee('whatsapp_business_app_onboarding', false)->assertSee('"cfg-1"', false)->assertSee('connect.facebook.net', false);
        $this->get('/whatsapp/connect?state=forged')->assertStatus(400)->assertSee('الرابط هذا انتهى');
    }

    public function test_signup_keeps_the_business_token_subscribes_our_app_and_asks_for_the_sync(): void
    {
        $user = $this->linked();

        $row = DB::table('whatsapp_accounts')->where('user_id', $user->id)->first();
        $this->assertSame(['77700', '88800', 'active', 'coexist', '+201000000000', 'تاكسيستا'],
            [$row->waba_id, $row->phone_number_id, $row->status, $row->mode, $row->display_phone, $row->name]);
        $this->assertSame('biz-token', Crypt::decryptString($row->access_token));
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), 'oauth/access_token') && $r['code'] === 'meta-code' && $r['client_id'] === '900');
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/77700/subscribed_apps') && $r->hasHeader('Authorization', 'Bearer biz-token'));
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/88800/smb_app_data') && $r['sync_type'] === 'history');
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/88800/smb_app_data') && $r['sync_type'] === 'smb_app_state_sync');
        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), '/register') || str_contains($r->url(), 'request_code'));
    }

    public function test_the_account_is_found_from_the_token_when_metas_ids_did_not_arrive(): void
    {
        $this->fakeMeta();
        $user = User::factory()->create();

        $this->postJson('/api/v1/whatsapp/connect', ['state' => $this->stateFor($user), 'code' => 'meta-code'])
            ->assertOk()->assertJsonPath('data.mode', 'coexist');
        $this->assertSame('88800', DB::table('whatsapp_accounts')->where('user_id', $user->id)->value('phone_number_id'));
    }

    public function test_a_forged_or_expired_state_links_nothing(): void
    {
        $this->fakeMeta();
        $user = User::factory()->create();
        $state = $this->stateFor($user);

        $this->postJson('/api/v1/whatsapp/connect', ['state' => 'forged', 'code' => 'x'])->assertStatus(422)->assertJsonPath('code', 'bad_state');
        $this->travel(31)->minutes();
        $this->postJson('/api/v1/whatsapp/connect', ['state' => $state, 'code' => 'x'])->assertStatus(422)->assertJsonPath('code', 'bad_state');
        $this->assertSame(0, DB::table('whatsapp_accounts')->count());
        Http::assertNothingSent();
    }

    public function test_replies_use_the_merchants_token_and_templates_cost_no_units(): void
    {
        $user = $this->linked();
        $token = $user->createToken('mobile')->plainTextToken;
        $this->postWebhook(['entry' => [['changes' => [['field' => 'messages', 'value' => [
            'metadata' => ['phone_number_id' => '88800'],
            'messages' => [['from' => '218911111111', 'id' => 'wamid.IN1', 'type' => 'image', 'image' => ['id' => 'm1']]],
        ]]]]]])->assertOk();

        $this->withToken($token)->postJson('/api/v1/whatsapp/conversations/218911111111/text', ['text' => 'هلا'])->assertCreated();
        $this->withToken($token)->postJson('/api/v1/whatsapp/conversations/218911111111/template', ['template' => 'offer'])
            ->assertCreated()->assertJsonPath('data.units', 0);
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/88800/messages') && $r->hasHeader('Authorization', 'Bearer biz-token'));
        Http::assertNotSent(fn (ClientRequest $r) => $r->hasHeader('Authorization', 'Bearer platform-token'));
    }

    public function test_replies_typed_in_the_business_app_show_up_and_pause_the_assistant(): void
    {
        $user = $this->linked();
        $echo = ['entry' => [['changes' => [['field' => 'smb_message_echoes', 'value' => [
            'metadata' => ['phone_number_id' => '88800'],
            'message_echoes' => [['from' => '201000000000', 'to' => '218911111111', 'id' => 'wamid.ECHO1', 'timestamp' => (string) now()->timestamp,
                'type' => 'text', 'text' => ['body' => 'هلا، نعم متوفر']]],
        ]]]]]];

        $this->postWebhook($echo)->assertOk();
        $this->postWebhook($echo)->assertOk();

        $this->assertSame(1, DB::table('whatsapp_messages')->count());
        $message = DB::table('whatsapp_messages')->first();
        $this->assertSame(['218911111111', 'out', 'هلا، نعم متوفر', 0], [$message->wa_id, $message->direction, $message->body, (int) $message->by_bot]);
        $this->assertNotNull(DB::table('shop_contacts')->where('user_id', $user->id)->where('customer', '218911111111')->value('bot_paused_until'));
    }

    public function test_past_chats_from_the_app_are_kept_without_being_answered(): void
    {
        $this->linked();
        $old = (string) now()->subDays(3)->timestamp;

        $this->postWebhook(['entry' => [['changes' => [['field' => 'history', 'value' => [
            'metadata' => ['phone_number_id' => '88800'],
            'history' => [['threads' => [['id' => '218933333333', 'messages' => [
                ['from' => '218933333333', 'id' => 'wamid.H1', 'timestamp' => $old, 'type' => 'text', 'text' => ['body' => 'بكم الكيلو؟']],
                ['from' => '201000000000', 'id' => 'wamid.H2', 'timestamp' => $old, 'type' => 'text', 'text' => ['body' => 'بعشرة']],
            ]]]]],
        ]]]]]])->assertOk();

        $this->assertSame(['in', 'out'], DB::table('whatsapp_messages')->orderBy('id')->pluck('direction')->all());
        $this->assertTrue(DB::table('whatsapp_messages')->where('wamid', 'wamid.H1')->value('created_at') < now()->subDays(2));
        Http::assertNotSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/88800/messages'));
    }

    public function test_unlinking_never_deregisters_the_number_from_the_business_app(): void
    {
        $user = $this->linked();

        $this->withToken($user->createToken('mobile')->plainTextToken)->deleteJson('/api/v1/links/whatsapp')->assertOk();

        Http::assertSent(fn (ClientRequest $r) => $r->method() === 'DELETE' && str_ends_with($r->url(), '/77700/subscribed_apps'));
        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), 'deregister'));
        $this->assertSame(0, DB::table('whatsapp_accounts')->count());
    }

    public function test_the_business_app_option_stays_hidden_until_metas_signup_is_configured(): void
    {
        config(['chatflex.whatsapp.signup_config_id' => null]);
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;

        $this->withToken($token)->getJson('/api/v1/links')->assertJsonFragment(['app' => 'whatsapp', 'coexist' => false]);
        $this->withToken($token)->postJson('/api/v1/links/whatsapp')->assertNotFound();
    }
}
