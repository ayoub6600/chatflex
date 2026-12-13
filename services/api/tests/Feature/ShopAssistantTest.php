<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class ShopAssistantTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.links.geocode' => false,
            'chatflex.whatsapp' => ['waba_id' => '111', 'token' => 'platform-token', 'app_secret' => 'app-secret', 'verify_token' => 'vt', 'graph_version' => 'v21.0'],
            'chatflex.meta' => ['app_id' => '1707', 'app_secret' => 'app-secret', 'verify_token' => 'vt', 'graph_version' => 'v21.0'],
            'chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
    }

    private function inbound(string $text, string $wamid): array
    {
        return ['entry' => [['changes' => [['value' => [
            'metadata' => ['phone_number_id' => '555'],
            'contacts' => [['wa_id' => '218911111111', 'profile' => ['name' => 'سالم']]],
            'messages' => [['from' => '218911111111', 'id' => $wamid, 'type' => 'text', 'text' => ['body' => $text]]],
        ]]]]]];
    }

    private function postWebhook(array $payload, string $path = '/api/v1/whatsapp/webhook')
    {
        $body = json_encode($payload);

        return $this->call('POST', $path, [], [], [], [
            'CONTENT_TYPE' => 'application/json',
            'HTTP_X_HUB_SIGNATURE_256' => 'sha256='.hash_hmac('sha256', $body, 'app-secret'),
        ], $body);
    }

    /** @return array{0: User, 1: string} */
    private function merchant(int $units = 5): array
    {
        $user = User::factory()->create();
        DB::table('whatsapp_accounts')->insert(['user_id' => $user->id, 'waba_id' => '111', 'phone_number_id' => '555', 'status' => 'active',
            'display_phone' => '+218922222222', 'name' => 'محل النور', 'created_at' => now(), 'updated_at' => now()]);
        $planId = DB::table('plans')->insertGetId(['code' => 'biz'.$user->id, 'name_ar' => 'أعمال', 'name_en' => 'Business', 'price_minor' => 60000,
            'currency' => 'LYD', 'period_days' => 30, 'message_units' => $units, 'voice_minutes' => 0, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        DB::table('subscriptions')->insert(['user_id' => $user->id, 'plan_id' => $planId, 'starts_at' => now(), 'ends_at' => now()->addDays(30),
            'units_granted' => $units, 'units_remaining' => $units, 'price_minor' => 0, 'currency' => 'LYD', 'source' => 'test', 'created_at' => now(), 'updated_at' => now()]);

        return [$user, $user->createToken('mobile')->plainTextToken];
    }

    private function teach(string $token): void
    {
        $this->withToken($token)->patchJson('/api/v1/shop', ['name' => 'محل النور', 'hours' => 'من 9 الصبح لين 10 الليل', 'delivery' => 'توصيل داخل طرابلس 10 دينار'])->assertOk();
        $this->withToken($token)->postJson('/api/v1/shop/products', ['title' => 'عطر عود', 'price' => 85.5])->assertCreated();
        $this->withToken($token)->postJson('/api/v1/shop/faqs', ['title' => 'فيه استبدال؟', 'body' => 'إيه خلال 3 أيام بالفاتورة'])->assertCreated();
    }

    private function ai(string $reply): void
    {
        Http::fake([
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => $reply]]]]),
            'graph.facebook.com/v21.0/555/messages' => fn () => Http::response(['messages' => [['id' => 'wamid.OUT'.uniqid('', true)]]]),
        ]);
    }

    public function test_the_merchant_teaches_the_shop_and_cannot_switch_on_auto_reply_before_that(): void
    {
        [, $token] = $this->merchant();

        $this->withToken($token)->patchJson('/api/v1/shop', ['auto_reply' => true])->assertStatus(422)->assertJsonPath('code', 'not_ready');
        $this->teach($token);
        $this->withToken($token)->patchJson('/api/v1/shop', ['auto_reply' => true])->assertOk()
            ->assertJsonPath('data.auto_reply', true)->assertJsonPath('data.products.0.price', 85.5)
            ->assertJsonPath('data.faqs.0.body', 'إيه خلال 3 أيام بالفاتورة')->assertJsonPath('data.ready', true);

        $id = $this->withToken($token)->getJson('/api/v1/shop')->json('data.products.0.id');
        $this->withToken($token)->patchJson("/api/v1/shop/products/$id", ['available' => false])->assertOk()
            ->assertJsonPath('data.products.0.available', false)->assertJsonPath('data.products.0.price', 85.5);
        $this->withToken($token)->deleteJson("/api/v1/shop/products/$id")->assertOk()->assertJsonCount(0, 'data.products');
    }

    public function test_the_assistant_answers_a_customer_from_the_shop_facts_and_charges_one_unit(): void
    {
        $this->ai('هلا بيك! عطر العود بـ 85.5 دينار، والتوصيل داخل طرابلس بـ 10.');
        [$user, $token] = $this->merchant();
        $this->teach($token);
        $this->withToken($token)->patchJson('/api/v1/shop', ['auto_reply' => true])->assertOk();

        $this->postWebhook($this->inbound('بكم عطر العود؟', 'wamid.IN1'))->assertOk();

        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), 'openrouter.ai')
            && str_contains($r['messages'][0]['content'], 'عطر عود | السعر: 85.5 دينار')
            && str_contains($r['messages'][0]['content'], 'فيه استبدال؟'));
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/555/messages') && $r['text']['body'] === 'هلا بيك! عطر العود بـ 85.5 دينار، والتوصيل داخل طرابلس بـ 10.');
        $this->assertSame(4, (int) DB::table('subscriptions')->where('user_id', $user->id)->value('units_remaining'));
        $this->withToken($token)->getJson('/api/v1/whatsapp/conversations/218911111111')
            ->assertJsonPath('data.1.by_bot', true)->assertJsonPath('bot', 'on');
    }

    public function test_it_hands_off_to_the_merchant_and_stays_quiet_until_they_reply(): void
    {
        $this->ai('تمام، بنبلّغ صاحب المحل ويكلمك 🙏 [[HUMAN]]');
        [, $token] = $this->merchant();
        $this->teach($token);
        $this->withToken($token)->patchJson('/api/v1/shop', ['auto_reply' => true])->assertOk();

        $this->postWebhook($this->inbound('نبي نحكي مع صاحب المحل', 'wamid.IN1'))->assertOk();
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/555/messages') && $r['text']['body'] === 'تمام، بنبلّغ صاحب المحل ويكلمك 🙏');
        $this->withToken($token)->getJson('/api/v1/whatsapp/conversations')
            ->assertJsonPath('data.0.needs_human', true)->assertJsonPath('data.0.bot', 'paused');

        $this->postWebhook($this->inbound('وينك؟', 'wamid.IN2'))->assertOk();
        $this->assertSame(1, DB::table('whatsapp_messages')->where('by_bot', true)->count());

        // The merchant answers by hand: the assistant keeps quiet for a while, then comes back.
        $this->withToken($token)->postJson('/api/v1/whatsapp/conversations/218911111111/text', ['text' => 'هلا، أنا صاحب المحل'])->assertCreated();
        $this->withToken($token)->getJson('/api/v1/whatsapp/conversations/218911111111')->assertJsonPath('needs_human', false)->assertJsonPath('bot', 'paused');
        $this->travel(3)->hours();
        $this->withToken($token)->getJson('/api/v1/whatsapp/conversations/218911111111')->assertJsonPath('bot', 'on');

        $this->withToken($token)->postJson('/api/v1/shop/contacts/whatsapp/218911111111/bot', ['on' => false])->assertOk()->assertJsonPath('data.bot', 'off');
        $this->postWebhook($this->inbound('سلام', 'wamid.IN3'))->assertOk();
        $this->assertSame(1, DB::table('whatsapp_messages')->where('by_bot', true)->count());
    }

    public function test_nothing_is_sent_without_balance_or_when_auto_reply_is_off(): void
    {
        $this->ai('هلا بيك');
        [$user, $token] = $this->merchant(0);
        $this->teach($token);

        $this->postWebhook($this->inbound('سلام', 'wamid.IN1'))->assertOk();
        Http::assertNothingSent();

        $this->withToken($token)->patchJson('/api/v1/shop', ['auto_reply' => true])->assertOk();
        $this->postWebhook($this->inbound('سلام', 'wamid.IN2'))->assertOk();
        Http::assertNothingSent();
        $this->assertNotNull(DB::table('shop_profiles')->where('user_id', $user->id)->value('balance_warned_at'));
    }

    public function test_a_failed_reply_gives_the_unit_back(): void
    {
        Http::fake(['openrouter.ai/*' => Http::response(['error' => 'down'], 500)]);
        [$user, $token] = $this->merchant();
        $this->teach($token);
        $this->withToken($token)->patchJson('/api/v1/shop', ['auto_reply' => true])->assertOk();

        $this->postWebhook($this->inbound('سلام', 'wamid.IN1'))->assertOk();

        $this->assertSame(5, (int) DB::table('subscriptions')->where('user_id', $user->id)->value('units_remaining'));
        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), 'graph.facebook.com'));
    }

    public function test_messenger_customers_get_answers_too(): void
    {
        Http::fake([
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'نفتحوا من 9 الصبح.']]]]),
            'graph.facebook.com/v21.0/me/messages*' => Http::response(['message_id' => 'm.OUT1']),
            'graph.facebook.com/*' => Http::response(['name' => 'سالم']),
        ]);
        [$user, $token] = $this->merchant();
        DB::table('meta_pages')->insert(['user_id' => $user->id, 'page_id' => '900', 'name' => 'محل النور', 'access_token' => encrypt('page-token'),
            'created_at' => now(), 'updated_at' => now()]);
        $this->teach($token);
        $this->withToken($token)->patchJson('/api/v1/shop', ['auto_reply' => true])->assertOk();

        $this->postWebhook(['object' => 'page', 'entry' => [['id' => '900', 'messaging' => [[
            'sender' => ['id' => '7001'], 'recipient' => ['id' => '900'], 'message' => ['mid' => 'm.IN1', 'text' => 'امتى تفتحوا؟'],
        ]]]]], '/api/v1/meta/webhook')->assertOk();

        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), '/me/messages') && $r['message']['text'] === 'نفتحوا من 9 الصبح.');
        $this->assertSame(1, DB::table('meta_messages')->where('by_bot', true)->count());
    }

    public function test_the_merchant_previews_an_answer_without_sending_it(): void
    {
        $this->ai('إيه نستبدلوا خلال 3 أيام بالفاتورة.');
        [, $token] = $this->merchant();
        $this->teach($token);

        $this->withToken($token)->postJson('/api/v1/shop/preview', ['message' => 'نقدر نبدل؟'])->assertOk()
            ->assertJsonPath('data.text', 'إيه نستبدلوا خلال 3 أيام بالفاتورة.')->assertJsonPath('data.handoff', false);
        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), 'graph.facebook.com'));
    }
}
