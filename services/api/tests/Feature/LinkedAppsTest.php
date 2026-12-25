<?php

namespace Tests\Feature;

use App\Domains\Links\LinkedApps;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class LinkedAppsTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.links.geocode' => false, 'chatflex.links.apps.otlop' => ['base_url' => 'https://otlop.test', 'secret' => 'otlop-secret'],
            'chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
    }

    private function link(User $user): void
    {
        DB::table('linked_accounts')->insert(['user_id' => $user->id, 'app' => 'otlop', 'name' => 'سالم', 'token' => Crypt::encryptString('partner-token'),
            'linked_at' => now(), 'created_at' => now(), 'updated_at' => now()]);
    }

    public function test_apps_without_a_base_url_stay_soon_and_linking_swaps_the_code_for_a_token(): void
    {
        Http::fake(['otlop.test/api/chatflex/token' => Http::response(['access_token' => 'partner-token', 'user' => ['id' => 77, 'name' => 'سالم']])]);
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;

        $this->withToken($token)->getJson('/api/v1/links')->assertOk()
            ->assertJsonPath('data.0.app', 'otlop')->assertJsonPath('data.0.status', 'available')
            ->assertJsonPath('data.1.app', 'taxista')->assertJsonPath('data.1.status', 'soon');
        $this->withToken($token)->postJson('/api/v1/links/taxista')->assertNotFound();

        $url = $this->withToken($token)->postJson('/api/v1/links/otlop')->assertOk()->json('data.url');
        $this->assertStringStartsWith('https://otlop.test/chatflex/authorize?', $url);
        parse_str((string) parse_url($url, PHP_URL_QUERY), $query);
        $this->assertStringEndsWith('/api/v1/links/otlop/callback', $query['redirect_uri']);

        $this->get('/api/v1/links/otlop/callback?code=abc&state=tampered')->assertStatus(400);
        $this->get('/api/v1/links/otlop/callback?'.http_build_query(['code' => 'abc', 'state' => $query['state']]))->assertOk()->assertSee('تم الربط');
        Http::assertSent(fn (ClientRequest $r) => $r->url() === 'https://otlop.test/api/chatflex/token' && $r['code'] === 'abc' && $r['client_secret'] === 'otlop-secret');
        $this->assertSame('partner-token', Crypt::decryptString(DB::table('linked_accounts')->where('user_id', $user->id)->value('token')));
        $this->withToken($token)->getJson('/api/v1/links')->assertJsonPath('data.0.status', 'linked')->assertJsonPath('data.0.account', 'سالم');
    }

    public function test_the_assistant_searches_then_prepares_an_order_that_needs_a_confirm_tap(): void
    {
        Http::fake([
            'otlop.test/api/chatflex/v1/search*' => Http::response(['results' => [['id' => 'p553', 'title' => 'بيتزا مارغريتا', 'subtitle' => 'مطعم الريف', 'price_minor' => 25000]]]),
            'otlop.test/api/chatflex/v1/quote' => Http::response(['quote_id' => 'q1', 'summary_ar' => 'بيتزا مارغريتا من مطعم الريف', 'lines' => [['title' => 'بيتزا مارغريتا', 'qty' => 1, 'price_minor' => 25000]],
                'total_minor' => 30000, 'currency' => 'LYD', 'payment_ar' => 'كاش عند الاستلام', 'expires_at' => now()->addMinutes(10)->toIso8601String()]),
            'otlop.test/api/chatflex/v1/orders' => Http::response(['order_id' => 'o9', 'status' => 'placed', 'summary_ar' => 'طلبك في الطريق']),
            'openrouter.ai/*' => Http::sequence()
                ->push(['choices' => [['message' => ['content' => "تمام، شوف هذول:\n[[FIND otlop]] بيتزا"]]]])
                ->push(['choices' => [['message' => ['content' => "باهي، جهزتلك الطلب.\n[[ORDER otlop]] {\"store_id\":\"s1\",\"items\":[{\"product_id\":\"p553\",\"qty\":1}],\"address\":{\"text\":\"حي الأندلس\"}}"]]]]),
        ]);
        $user = User::factory()->create();
        $this->link($user);
        $token = $user->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'طلب', 'request_key' => '4b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a21'])->json('data.id');

        $found = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'نبي بيتزا', 'request_key' => '5b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a21'])->assertCreated();
        $this->assertStringContainsString('بيتزا مارغريتا (مطعم الريف) — 25 د.ل [#p553]', $found->json('data.1.content'));
        $this->assertStringNotContainsString('[[FIND', $found->json('data.1.content'));
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), 'openrouter.ai') && str_contains($r['messages'][0]['content'], 'أطلب (otlop)'));
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), '/v1/search') && $r->hasHeader('Authorization', 'Bearer partner-token'));

        $ordered = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'الأولى', 'request_key' => '6b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a21'])
            ->assertCreated()->assertJsonPath('meta.quote.total_minor', 30000)->assertJsonPath('meta.quote.payment', 'كاش عند الاستلام');
        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), '/v1/orders'));
        $quote = $ordered->json('meta.quote.id');

        $this->withToken($token)->postJson("/api/v1/links/quotes/{$quote}/confirm")->assertOk()->assertJsonPath('data.order_id', 'o9');
        $this->withToken($token)->postJson("/api/v1/links/quotes/{$quote}/confirm")->assertOk()->assertJsonPath('data.order_id', 'o9');
        Http::assertSentCount(5);
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), '/v1/orders') && $r['quote_id'] === 'q1' && is_string($r['idempotency_key']));

        $stranger = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->app['auth']->forgetGuards();
        $this->withToken($stranger)->postJson("/api/v1/links/quotes/{$quote}/confirm")->assertStatus(422);
    }

    public function test_an_ordered_card_comes_back_with_its_status_and_can_be_cancelled(): void
    {
        Http::fake([
            'otlop.test/api/chatflex/v1/quote' => Http::response(['quote_id' => 'q1', 'summary_ar' => 'بيتزا من مطعم الريف', 'lines' => [], 'total_minor' => 30000, 'payment_ar' => 'كاش']),
            'otlop.test/api/chatflex/v1/orders' => Http::response(['order_id' => 'o9', 'status' => 'placed', 'status_ar' => 'وصل للمطعم', 'summary_ar' => 'تمام'], 201),
            'otlop.test/api/chatflex/v1/orders/o9' => Http::response(['order_id' => 'o9', 'status' => 'preparing', 'status_ar' => 'المطعم يجهز فيه', 'can_cancel' => true]),
            'otlop.test/api/chatflex/v1/orders/o9/cancel' => Http::response(['order_id' => 'o9', 'status' => 'cancelled', 'status_ar' => 'تلغى']),
            'openrouter.ai/*' => Http::sequence()
                ->push(['choices' => [['message' => ['content' => "جهزتلك الطلب.\n[[ORDER otlop]] {\"store_id\":\"s1\",\"items\":[{\"product_id\":\"p1\",\"qty\":1}],\"address\":{\"text\":\"الأندلس\"}}"]]]])
                ->push(['choices' => [['message' => ['content' => 'المطعم يجهز فيه توا.']]]]),
        ]);
        $user = User::factory()->create();
        $this->link($user);
        $token = $user->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'طلب', 'request_key' => '4b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a22'])->json('data.id');
        $quote = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'نبي بيتزا', 'request_key' => '5b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a22'])
            ->assertCreated()->json('meta.quote.id');

        $this->withToken($token)->getJson("/api/v1/conversations/{$id}")->assertJsonPath('data.messages.1.quote.id', $quote)->assertJsonPath('data.messages.1.quote.state', 'open');
        $this->withToken($token)->getJson("/api/v1/links/quotes/{$quote}/order")->assertNotFound();

        $this->withToken($token)->postJson("/api/v1/links/quotes/{$quote}/confirm")->assertOk()
            ->assertJsonPath('data.order.status_ar', 'وصل للمطعم')->assertJsonPath('data.order.active', true);
        $this->travel(2)->minutes();
        $this->withToken($token)->getJson("/api/v1/links/quotes/{$quote}/order")->assertOk()
            ->assertJsonPath('data.status_ar', 'المطعم يجهز فيه')->assertJsonPath('data.can_cancel', true);
        $this->withToken($token)->getJson("/api/v1/conversations/{$id}")->assertJsonPath('data.messages.1.quote.state', 'ordered')
            ->assertJsonPath('data.messages.1.quote.order.status_ar', 'المطعم يجهز فيه');

        // «وين وصل طلبي؟»: the assistant is told today's orders and their status.
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'وين وصل طلبي؟', 'request_key' => '6b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a22'])->assertCreated();
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), 'openrouter.ai') && str_contains(json_encode($r['messages'], JSON_UNESCAPED_UNICODE), 'الحالة: المطعم يجهز فيه (يقدر يلغيه)'));

        $this->withToken($token)->postJson("/api/v1/links/quotes/{$quote}/cancel")->assertOk()
            ->assertJsonPath('data.status', 'cancelled')->assertJsonPath('data.active', false)->assertJsonPath('data.can_cancel', false);
        Http::assertSent(fn (ClientRequest $r) => $r->method() === 'POST' && str_ends_with($r->url(), '/v1/orders/o9/cancel'));

        $stranger = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->app['auth']->forgetGuards();
        $this->withToken($stranger)->postJson("/api/v1/links/quotes/{$quote}/cancel")->assertStatus(422);
    }

    public function test_extract_ignores_unknown_apps_and_bad_json(): void
    {
        $this->assertSame(['text' => 'هلا', 'find' => null, 'order' => null], LinkedApps::extract("هلا\n[[FIND amazon]] x\n[[ORDER otlop]] {bad"));
    }

    public function test_a_taxi_order_gets_coordinates_for_typed_places(): void
    {
        config(['chatflex.links.geocode' => true, 'chatflex.links.apps.taxista' => ['base_url' => 'https://taxista.test', 'secret' => 's']]);
        Http::fake([
            'nominatim.openstreetmap.org/*' => Http::response([['lat' => '32.8872', 'lon' => '13.1913']]),
            'taxista.test/api/chatflex/v1/quote' => Http::response(['quote_id' => 'q7', 'summary_ar' => 'تاكسي للمطار', 'total_minor' => 35000, 'payment_ar' => 'كاش للكابتن',
                'options' => [['ride_type' => 'economy', 'title' => 'اقتصادي', 'price_minor' => 35000, 'bidding' => false]]]),
        ]);
        $user = User::factory()->create();
        DB::table('linked_accounts')->insert(['user_id' => $user->id, 'app' => 'taxista', 'token' => Crypt::encryptString('t'), 'linked_at' => now(), 'created_at' => now(), 'updated_at' => now()]);

        $quote = app(LinkedApps::class)->quote($user, 'taxista', ['pickup' => ['text' => 'حي الأندلس، طرابلس'], 'dropoff' => ['text' => 'مطار معيتيقة', 'lat' => 32.89, 'lng' => 13.27]]);

        $this->assertSame(35000, $quote['total_minor']);
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), 'nominatim') && $r['countrycodes'] === 'ly');
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), '/v1/quote') && $r['pickup']['lat'] === 32.8872 && $r['dropoff']['lat'] === 32.89);
        Http::assertSentCount(3);
        $this->assertSame('economy', $quote['options'][0]['ride_type']);
        $this->assertSame(['text' => 'مطار معيتيقة', 'lat' => 32.89, 'lng' => 13.27], $quote['route']['to']);
    }

    private function taxi(User $user): void
    {
        config(['chatflex.links.apps.taxista' => ['base_url' => 'https://taxista.test', 'secret' => 's']]);
        DB::table('linked_accounts')->insert(['user_id' => $user->id, 'app' => 'taxista', 'token' => Crypt::encryptString('t'), 'linked_at' => now(), 'created_at' => now(), 'updated_at' => now()]);
    }

    public function test_an_open_ride_has_no_total_and_home_comes_from_saved_places(): void
    {
        Http::fake([
            'taxista.test/api/chatflex/v1/places' => Http::response(['saved' => [['id' => 1, 'name' => 'البيت', 'lat' => 32.85, 'lng' => 13.1, 'text' => 'قرجي، طرابلس']], 'max_saved' => 4, 'recent' => [['lat' => 32.9, 'lng' => 13.2, 'text' => 'سوق الجمعة', 'times' => 2]]]),
            'taxista.test/api/chatflex/v1/prefs' => Http::response(['ride_type' => ['id' => 'rt-1', 'title' => 'عادية', 'bidding' => false], 'usual_pickup' => ['lat' => 32.85, 'lng' => 13.1, 'text' => 'قرجي', 'times' => 5]]),
            'taxista.test/api/chatflex/v1/quote' => Http::response(['quote_id' => 'q8', 'summary_ar' => 'رحلة مفتوحة بالعداد', 'open_ride' => true, 'total_minor' => null,
                'ride_type' => 'economy', 'meter' => ['opening_minor' => 5000, 'included_km' => 2, 'per_km_minor' => 1500, 'text_ar' => 'فتح العداد 5 د.ل']]),
        ]);
        $user = User::factory()->create();
        $this->taxi($user);

        $quote = app(LinkedApps::class)->quote($user, 'taxista', ['pickup' => ['text' => 'الحوش']]);

        $this->assertNull($quote['total_minor']);
        $this->assertTrue($quote['open_ride']);
        $this->assertSame(1500, $quote['meter']['per_km_minor']);
        $this->assertSame('فتح العداد 5 د.ل', $quote['meter']['text']);
        $context = app(LinkedApps::class)->context($user, ['taxista']);
        $this->assertStringContainsString('البيت (قرجي، طرابلس)', $context);
        $this->assertStringContainsString('سوق الجمعة', $context);
        $this->assertStringContainsString('عادية (ride_type: "rt-1")', $context);
        $this->assertStringContainsString('مكان ركوبه المعتاد: قرجي', $context);
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), '/v1/quote') && $r['pickup']['lat'] === 32.85 && ! isset($r['dropoff']));
    }

    public function test_after_a_ride_the_customer_can_save_the_destination_and_change_the_ride_type(): void
    {
        Http::fake([
            'taxista.test/api/chatflex/v1/places' => Http::sequence()->push(['saved' => [], 'recent' => []])->push(['saved' => [], 'recent' => []])->push(['saved' => [], 'recent' => []])->push(['ok' => true], 201),
            'taxista.test/api/chatflex/v1/quote' => Http::sequence()
                ->push(['quote_id' => 'q1', 'total_minor' => 20000, 'ride_type' => 'economy', 'options' => [['ride_type' => 'economy', 'title' => 'عادية'], ['ride_type' => 'comfort', 'title' => 'مريحة']]])
                ->push(['quote_id' => 'q2', 'total_minor' => 30000, 'ride_type' => 'comfort', 'options' => [['ride_type' => 'economy', 'title' => 'عادية'], ['ride_type' => 'comfort', 'title' => 'مريحة']]]),
            'taxista.test/api/chatflex/v1/orders' => Http::response(['order_id' => 77, 'status' => 'searching', 'summary_ar' => 'ندوروا في كابتن'], 201),
        ]);
        $user = User::factory()->create();
        $this->taxi($user);
        $token = $user->createToken('t')->plainTextToken;
        $first = app(LinkedApps::class)->quote($user, 'taxista', ['pickup' => ['text' => 'قرجي', 'lat' => 32.85, 'lng' => 13.1], 'dropoff' => ['text' => 'جامع مولاي محمد، طرابلس', 'lat' => 32.9, 'lng' => 13.18]]);
        $this->assertSame('عادية', $first['ride_type_title']);

        $second = $this->withToken($token)->postJson("/api/v1/links/quotes/{$first['id']}/requote", ['ride_type' => 'comfort'])
            ->assertOk()->assertJsonPath('data.ride_type_title', 'مريحة')->assertJsonPath('data.total_minor', 30000)->json('data');
        $this->withToken($token)->postJson("/api/v1/links/quotes/{$first['id']}/confirm")->assertStatus(422);

        $this->withToken($token)->postJson("/api/v1/links/quotes/{$second['id']}/confirm")
            ->assertOk()->assertJsonPath('data.save_place.text', 'جامع مولاي محمد، طرابلس');
        $this->withToken($token)->postJson('/api/v1/links/taxista/places', ['name' => 'الجامع', 'text' => 'جامع مولاي محمد، طرابلس', 'lat' => 32.9, 'lng' => 13.18])
            ->assertCreated();
        Http::assertSent(fn (ClientRequest $r) => $r->method() === 'POST' && str_ends_with($r->url(), '/v1/places') && $r['name'] === 'الجامع');
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), '/v1/quote') && ($r['ride_type'] ?? null) === 'comfort' && $r['dropoff']['lat'] === 32.9);
    }

    public function test_taxista_linking_opens_the_taxista_app_first(): void
    {
        $user = User::factory()->create();
        config(['chatflex.links.apps.taxista' => ['base_url' => 'https://taxista.test', 'secret' => 's']]);

        $data = $this->withToken($user->createToken('t')->plainTextToken)->postJson('/api/v1/links/taxista')->assertOk()->json('data');

        $this->assertStringStartsWith('taxistarider://open/chatflex/authorize?state=', $data['app_url']);
        $this->assertStringStartsWith('https://taxista.test/chatflex/authorize?state=', $data['url']);
    }

    public function test_a_ride_from_my_current_location_waits_for_the_phone_then_gets_its_price(): void
    {
        config(['chatflex.links.geocode' => true]);
        Http::fake([
            'nominatim.openstreetmap.org/reverse*' => Http::response(['address' => ['road' => 'طريق قرجي', 'suburb' => 'قرجي', 'city' => 'طرابلس']]),
            'nominatim.openstreetmap.org/search*' => Http::response([['lat' => '32.89', 'lon' => '13.27']]),
            'taxista.test/api/chatflex/v1/places' => Http::response(['saved' => [], 'recent' => []]),
            'taxista.test/api/chatflex/v1/prefs' => Http::response([]),
            'taxista.test/api/chatflex/v1/quote' => Http::response(['quote_id' => 'q5', 'summary_ar' => 'تاكسي للمطار', 'total_minor' => 35000]),
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => "باهي.\n[[ORDER taxista]] {\"pickup\":{\"current\":true},\"dropoff\":{\"text\":\"مطار معيتيقة، طرابلس\"}}"]]]]),
        ]);
        $user = User::factory()->create(['name' => 'سالم <b>']);
        $this->taxi($user);
        $token = $user->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'تاكسي', 'request_key' => '4b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a31'])->json('data.id');

        $card = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'خذ موقعي الحالي', 'can_locate' => true, 'request_key' => '5b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a31'])
            ->assertCreated()->assertJsonPath('meta.quote.needs_location', true)->assertJsonMissingPath('meta.quote.request')->json('meta.quote.id');
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), 'openrouter.ai') && str_contains($r['messages'][0]['content'], '"pickup":{"current":true}'));
        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), '/v1/quote'));
        $this->withToken($token)->getJson("/api/v1/conversations/{$id}")->assertJsonPath('data.messages.1.quote.state', 'locating')->assertJsonMissingPath('data.messages.1.quote.request');
        $this->withToken($token)->postJson("/api/v1/links/quotes/{$card}/confirm")->assertStatus(422);
        $this->withToken($token)->postJson("/api/v1/links/quotes/{$card}/locate")->assertStatus(409);

        $url = $this->withToken($token)->postJson('/api/v1/location/link')->assertCreated()->json('data.url');
        $this->withToken($token)->getJson('/api/v1/location')->assertJsonPath('data.ready', false);
        $path = parse_url($url, PHP_URL_PATH);
        $this->get($path)->assertOk()->assertSee('خذ موقعي الحالي')->assertSee('سالم')->assertDontSee('<b>', false);
        $this->postJson('/api/v1'.$path, ['lat' => 200, 'lng' => 13])->assertStatus(422);
        $this->postJson('/api/v1'.$path, ['lat' => 32.8612, 'lng' => 13.1204])->assertCreated();
        // One use only.
        $this->postJson('/api/v1'.$path, ['lat' => 1, 'lng' => 1])->assertStatus(410);
        $this->get($path)->assertStatus(410);
        $this->withToken($token)->getJson('/api/v1/location')->assertJsonPath('data.ready', true)->assertJsonPath('data.text', 'طريق قرجي، قرجي، طرابلس');

        $stranger = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->app['auth']->forgetGuards();
        $this->withToken($stranger)->getJson('/api/v1/location')->assertJsonPath('data.ready', false);
        $this->withToken($stranger)->postJson("/api/v1/links/quotes/{$card}/locate")->assertStatus(409);

        $this->app['auth']->forgetGuards();
        $price = $this->withToken($token)->postJson("/api/v1/links/quotes/{$card}/locate")->assertOk()
            ->assertJsonPath('data.total_minor', 35000)->assertJsonPath('data.route.from.text', 'طريق قرجي، قرجي، طرابلس')->json('data.id');
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), '/v1/quote') && $r['pickup']['lat'] === 32.8612);
        $this->withToken($token)->getJson("/api/v1/conversations/{$id}")->assertJsonPath('data.messages.1.quote.id', $price)->assertJsonPath('data.messages.1.quote.state', 'open');

        // The point is old after a few minutes: the phone is asked again.
        $this->assertArrayNotHasKey('needs_location', app(LinkedApps::class)->prepare($user, 'taxista', ['pickup' => ['text' => 'موقعي الحالي']], true));
        $this->travel(6)->minutes();
        $this->assertTrue(app(LinkedApps::class)->prepare($user, 'taxista', ['pickup' => ['text' => 'من مكاني']], true)['needs_location']);
        // An older app without the button gets a clear way out, not a dead card.
        $links = app(LinkedApps::class);
        $this->assertNull($links->prepare($user, 'taxista', ['pickup' => ['current' => true]], false));
        $this->assertStringContainsString('حدّث التطبيق', $links->lastError);
    }

    public function test_an_unknown_place_is_named_and_a_silent_map_is_asked_again(): void
    {
        config(['chatflex.links.geocode' => true]);
        $user = User::factory()->create();
        $this->taxi($user);
        Http::fake([
            'nominatim.openstreetmap.org/*' => Http::sequence()->push('', 503)->push([])->push([['lat' => '32.86', 'lon' => '13.12']]),
            'taxista.test/api/chatflex/v1/places' => Http::response(['saved' => [], 'recent' => []]),
            'taxista.test/api/chatflex/v1/quote' => Http::response(['quote_id' => 'q6', 'total_minor' => 9000]),
        ]);
        $links = app(LinkedApps::class);
        $ride = ['pickup' => ['text' => 'جنب جامع القدس، طرابلس'], 'dropoff' => ['text' => 'المطار', 'lat' => 32.9, 'lng' => 13.2]];

        $this->assertNull($links->quote($user, 'taxista', $ride));
        $this->assertStringContainsString('ما لقيتش «جنب جامع القدس، طرابلس»', $links->lastError);
        $this->assertSame(9000, $links->quote($user, 'taxista', $ride)['total_minor']);
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), 'nominatim') && $r['q'] === 'جامع القدس، طرابلس');
    }
}
