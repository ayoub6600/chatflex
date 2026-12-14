<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

/** A shop's WhatsApp Business app number linked through Meta's signup, still working on the phone. */
class WhatsAppCoexistTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.links.geocode' => false, 'chatflex.whatsapp' => [
            'waba_id' => '111', 'token' => 'platform-token', 'app_secret' => 'app-secret', 'verify_token' => 'vt',
            'graph_version' => 'v21.0', 'signup_config_id' => 'cfg-1', 'app_id' => 'app-1',
        ]]);
    }

    private function postWebhook(array $payload)
    {
        $body = json_encode($payload);

        return $this->call('POST', '/api/v1/whatsapp/webhook', [], [], [], [
            'CONTENT_TYPE' => 'application/json', 'HTTP_X_HUB_SIGNATURE_256' => 'sha256='.hash_hmac('sha256', $body, 'app-secret'),
        ], $body);
    }

    private function stateFromApp(User $user): string
    {
        $url = $this->withToken($user->createToken('mobile')->plainTextToken)->getJson('/api/v1/whatsapp/connect')->assertOk()->json('data.url');
        parse_str((string) parse_url($url, PHP_URL_QUERY), $query);

        return $query['state'];
    }

    private function coexistMerchant(): User
    {
        $user = User::factory()->create();
        DB::table('whatsapp_accounts')->insert(['user_id' => $user->id, 'waba_id' => '77777', 'phone_number_id' => '88888', 'status' => 'active',
            'mode' => 'coexist', 'access_token' => Crypt::encryptString('shop-token'), 'created_at' => now(), 'updated_at' => now()]);

        return $user;
    }

    public function test_the_shop_links_its_business_app_number_without_registering_it(): void
    {
        Http::fake([
            'graph.facebook.com/v21.0/oauth/access_token*' => Http::response(['access_token' => 'shop-token']),
            'graph.facebook.com/v21.0/77777/phone_numbers*' => Http::response(['data' => [['id' => '88888']]]),
            'graph.facebook.com/v21.0/88888*' => Http::response(['display_phone_number' => '20 100 000 0000', 'verified_name' => 'محل النور']),
            'graph.facebook.com/v21.0/77777/subscribed_apps' => Http::response(['success' => true]),
        ]);
        $user = User::factory()->create();
        $state = $this->stateFromApp($user);

        $this->get('/whatsapp/connect?state='.urlencode($state))->assertOk()->assertSee('cfg-1')->assertSee('whatsapp_business_app_onboarding');
        $this->postJson('/api/v1/whatsapp/connect/complete', ['state' => $state, 'code' => 'abc', 'waba_id' => '77777'])
            ->assertOk()->assertJsonPath('data.linked', true);

        $row = DB::table('whatsapp_accounts')->where('user_id', $user->id)->first();
        $this->assertSame(['active', 'coexist', '88888', '+20 100 000 0000'], [$row->status, $row->mode, $row->phone_number_id, $row->display_phone]);
        $this->assertSame('shop-token', Crypt::decryptString($row->access_token));
        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), '/register'));
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '77777/subscribed_apps') && $r->hasHeader('Authorization', 'Bearer shop-token'));
    }

    public function test_a_forged_or_old_state_is_refused(): void
    {
        Http::fake();
        $this->postJson('/api/v1/whatsapp/connect/complete', ['state' => 'nope', 'code' => 'abc', 'waba_id' => '77777'])
            ->assertStatus(422)->assertJsonPath('code', 'bad_state');
        $old = Crypt::encryptString(json_encode(['u' => 1, 'a' => 'wa_coexist', 'e' => now()->subMinute()->timestamp]));
        $this->postJson('/api/v1/whatsapp/connect/complete', ['state' => $old, 'code' => 'abc', 'waba_id' => '77777'])
            ->assertStatus(422)->assertJsonPath('code', 'bad_state');
        Http::assertNothingSent();
    }

    public function test_replies_sent_from_the_phone_are_kept_and_pause_the_assistant(): void
    {
        $user = $this->coexistMerchant();
        $this->postWebhook(['entry' => [['id' => '77777', 'changes' => [['field' => 'smb_message_echoes', 'value' => [
            'metadata' => ['phone_number_id' => '88888'],
            'message_echoes' => [['from' => '201000000000', 'to' => '218911111111', 'id' => 'wamid.E1', 'type' => 'text', 'text' => ['body' => 'مرحبا، موجود']]],
        ]]]]]])->assertOk();

        $message = DB::table('whatsapp_messages')->where('wamid', 'wamid.E1')->first();
        $this->assertSame(['out', 'مرحبا، موجود', '218911111111'], [$message->direction, $message->body, $message->wa_id]);
        $this->assertNotNull(DB::table('shop_contacts')->where('user_id', $user->id)->where('customer', '218911111111')->value('bot_paused_until'));
    }

    public function test_sends_use_the_shops_own_token(): void
    {
        Http::fake(['graph.facebook.com/v21.0/88888/messages' => Http::response(['messages' => [['id' => 'wamid.OUT1']]])]);
        $user = $this->coexistMerchant();
        DB::table('whatsapp_messages')->insert(['whatsapp_account_id' => DB::table('whatsapp_accounts')->value('id'), 'wa_id' => '218911111111',
            'direction' => 'in', 'type' => 'text', 'body' => 'سلام', 'wamid' => 'wamid.IN', 'created_at' => now(), 'updated_at' => now()]);

        $this->withToken($user->createToken('mobile')->plainTextToken)
            ->postJson('/api/v1/whatsapp/conversations/218911111111/text', ['text' => 'أهلا'])->assertCreated();
        Http::assertSent(fn (ClientRequest $r) => $r->hasHeader('Authorization', 'Bearer shop-token'));
    }

    public function test_disconnecting_from_the_phone_unlinks_the_number(): void
    {
        $user = $this->coexistMerchant();
        $this->postWebhook(['entry' => [['id' => '77777', 'changes' => [['field' => 'account_update', 'value' => ['event' => 'PARTNER_REMOVED']]]]]])->assertOk();

        $row = DB::table('whatsapp_accounts')->where('user_id', $user->id)->first();
        $this->assertSame('removed', $row->status);
        $this->assertNull($row->access_token);
        $this->withToken($user->createToken('mobile')->plainTextToken)->getJson('/api/v1/whatsapp/connect')->assertOk();
    }
}
