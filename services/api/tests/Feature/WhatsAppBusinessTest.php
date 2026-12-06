<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class WhatsAppBusinessTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.links.geocode' => false,
            'chatflex.whatsapp' => ['waba_id' => '111', 'token' => 'platform-token', 'app_secret' => 'app-secret', 'verify_token' => 'vt', 'graph_version' => 'v21.0'],
            'chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
    }

    private function inbound(string $text, string $wamid = 'wamid.IN1'): array
    {
        return ['entry' => [['changes' => [['value' => [
            'metadata' => ['phone_number_id' => '555'],
            'contacts' => [['wa_id' => '218911111111', 'profile' => ['name' => 'سالم']]],
            'messages' => [['from' => '218911111111', 'id' => $wamid, 'type' => 'text', 'text' => ['body' => $text]]],
        ]]]]]];
    }

    private function postWebhook(array $payload, ?string $secret = 'app-secret')
    {
        $body = json_encode($payload);

        return $this->call('POST', '/api/v1/whatsapp/webhook', [], [], [], [
            'CONTENT_TYPE' => 'application/json',
            'HTTP_X_HUB_SIGNATURE_256' => 'sha256='.hash_hmac('sha256', $body, (string) $secret),
        ], $body);
    }

    private function linkedMerchant(): array
    {
        $user = User::factory()->create();
        DB::table('whatsapp_accounts')->insert(['user_id' => $user->id, 'waba_id' => '111', 'phone_number_id' => '555', 'status' => 'active',
            'display_phone' => '+218922222222', 'name' => 'محل النور', 'created_at' => now(), 'updated_at' => now()]);

        return [$user, $user->createToken('mobile')->plainTextToken];
    }

    public function test_a_merchant_adds_their_number_and_activates_it_with_metas_code(): void
    {
        Http::fake([
            'graph.facebook.com/v21.0/111/phone_numbers' => Http::response(['id' => '555']),
            'graph.facebook.com/v21.0/555/request_code' => Http::response(['success' => true]),
            'graph.facebook.com/v21.0/555/verify_code' => Http::response(['success' => true]),
            'graph.facebook.com/v21.0/555/register' => Http::response(['success' => true]),
        ]);
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;

        $this->withToken($token)->getJson('/api/v1/links')->assertJsonFragment(['app' => 'whatsapp', 'status' => 'available']);
        $this->withToken($token)->postJson('/api/v1/whatsapp/number', ['cc' => '218', 'number' => '922222222', 'name' => 'محل النور'])
            ->assertOk()->assertJsonPath('data.status', 'pending');
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/111/phone_numbers') && $r['cc'] === '218'
            && $r->hasHeader('Authorization', 'Bearer platform-token'));
        $this->withToken($token)->postJson('/api/v1/whatsapp/number/verify', ['code' => '123456'])
            ->assertOk()->assertJsonPath('data.status', 'linked');
        $this->assertSame('active', DB::table('whatsapp_accounts')->where('user_id', $user->id)->value('status'));
    }

    public function test_the_webhook_needs_metas_signature_and_stores_customer_messages_once(): void
    {
        [$user, $token] = $this->linkedMerchant();

        $this->postWebhook($this->inbound('عندكم توصيل؟'), 'wrong')->assertStatus(401);
        $this->postWebhook($this->inbound('عندكم توصيل؟'))->assertOk();
        $this->postWebhook($this->inbound('عندكم توصيل؟'))->assertOk();
        $this->assertSame(1, DB::table('whatsapp_messages')->count());

        $this->withToken($token)->getJson('/api/v1/whatsapp/conversations')
            ->assertJsonPath('data.0.wa_id', '218911111111')->assertJsonPath('data.0.name', 'سالم')->assertJsonPath('data.0.open', true);
        $this->withToken($token)->getJson('/api/v1/whatsapp/conversations/218911111111')
            ->assertJsonPath('data.0.body', 'عندكم توصيل؟')->assertJsonPath('open', true);
        $this->get('/api/v1/whatsapp/webhook?hub_mode=subscribe&hub_verify_token=vt&hub_challenge=42')->assertOk()->assertSee('42');
        $this->get('/api/v1/whatsapp/webhook?hub_mode=subscribe&hub_verify_token=no&hub_challenge=42')->assertStatus(403);
    }

    public function test_replies_go_out_inside_the_free_window_and_are_refused_after_it(): void
    {
        Http::fake([
            'graph.facebook.com/v21.0/555/messages' => Http::sequence()->push(['messages' => [['id' => 'wamid.OUT1']]])->push(['messages' => [['id' => 'wamid.OUT2']]]),
            'graph.facebook.com/v21.0/555/media' => Http::response(['id' => 'media-1']),
        ]);
        [, $token] = $this->linkedMerchant();
        $this->postWebhook($this->inbound('سلام'))->assertOk();

        $this->withToken($token)->postJson('/api/v1/whatsapp/conversations/218911111111/text', ['text' => 'هلا، نعم عندنا توصيل'])->assertCreated();
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/555/messages') && $r['type'] === 'text' && $r['to'] === '218911111111');

        $voice = UploadedFile::fake()->createWithContent('v.ogg', "OggS\0\2voice")->mimeType('audio/ogg');
        $this->withToken($token)->post('/api/v1/whatsapp/conversations/218911111111/voice', ['audio' => $voice], ['Accept' => 'application/json'])->assertCreated();
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/555/messages') && $r['type'] === 'audio' && $r['audio']['voice'] === true);

        $this->travel(25)->hours();
        $this->withToken($token)->postJson('/api/v1/whatsapp/conversations/218911111111/text', ['text' => 'عرض جديد'])
            ->assertStatus(422)->assertJsonPath('code', 'window_closed');
    }

    public function test_the_assistant_suggests_a_reply_but_never_sends_it(): void
    {
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'هلا بيك، التوصيل متوفر [السعر].']]]])]);
        [, $token] = $this->linkedMerchant();
        $this->postWebhook($this->inbound('عندكم توصيل؟'))->assertOk();

        $this->withToken($token)->postJson('/api/v1/whatsapp/conversations/218911111111/suggest')
            ->assertOk()->assertJsonPath('data.text', 'هلا بيك، التوصيل متوفر [السعر].');
        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), 'graph.facebook.com'));
        $this->assertSame(1, DB::table('whatsapp_messages')->count());
    }

    public function test_a_template_is_paid_from_chatflex_units_and_refused_without_balance(): void
    {
        config(['chatflex.whatsapp.template_units' => 3]);
        Http::fake(['graph.facebook.com/v21.0/555/messages' => Http::sequence()
            ->push(['messages' => [['id' => 'wamid.T1']]])->push(['error' => ['code' => 131026]], 400)]);
        [$user, $token] = $this->linkedMerchant();
        $planId = DB::table('plans')->insertGetId(['code' => 'wa', 'name_ar' => 'شهري', 'name_en' => 'Monthly', 'price_minor' => 1000,
            'currency' => 'LYD', 'period_days' => 30, 'message_units' => 5, 'voice_minutes' => 0, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        DB::table('subscriptions')->insert(['user_id' => $user->id, 'plan_id' => $planId, 'starts_at' => now(), 'ends_at' => now()->addDays(30),
            'units_granted' => 5, 'units_remaining' => 5, 'price_minor' => 0, 'currency' => 'LYD', 'source' => 'test', 'created_at' => now(), 'updated_at' => now()]);
        $send = fn () => $this->withToken($token)->postJson('/api/v1/whatsapp/conversations/218911111111/template', ['template' => 'offer', 'params' => ['سالم']]);

        $send()->assertCreated()->assertJsonPath('data.units', 3);
        Http::assertSent(fn (ClientRequest $r) => $r['type'] === 'template' && $r['template']['name'] === 'offer' && $r['template']['language']['code'] === 'ar');
        $this->assertSame(2, (int) DB::table('subscriptions')->where('user_id', $user->id)->value('units_remaining'));

        $send()->assertStatus(402)->assertJsonPath('code', 'no_balance');
        DB::table('subscriptions')->where('user_id', $user->id)->update(['units_remaining' => 4]);
        $send()->assertStatus(502)->assertJsonPath('code', 'send_failed');
        $this->assertSame(4, (int) DB::table('subscriptions')->where('user_id', $user->id)->value('units_remaining'));
    }

    public function test_it_stays_soon_until_the_platform_number_account_is_configured(): void
    {
        config(['chatflex.whatsapp.token' => null]);
        $user = User::factory()->create();

        $this->withToken($user->createToken('mobile')->plainTextToken)->getJson('/api/v1/links')
            ->assertJsonFragment(['app' => 'whatsapp', 'status' => 'soon']);
    }
}
