<?php

namespace Tests\Feature;

use App\Domains\Ai\Live\LiveTools;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class LiveCallTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const AUTH_URL = 'https://generativelanguage.googleapis.com/v1beta/auth_tokens';

    protected function setUp(): void
    {
        parent::setUp();
        config([
            'chatflex.speech.gemini.key' => 'server-live-secret',
            'chatflex.live.enabled' => true,
            'chatflex.live.paid_key' => false,
            'chatflex.live.allow_emails' => ' Tester@Example.com ,other@example.com',
            'chatflex.speech.free_voice_seconds' => 180,
        ]);
    }

    private function owner(): User
    {
        $owner = User::factory()->create(['name' => 'أيوب']);
        $owner->forceFill(['is_admin' => true])->save();

        return $owner;
    }

    public function test_the_owner_gets_a_locked_single_use_token_and_the_key_never_leaves(): void
    {
        Http::preventStrayRequests();
        Http::fake([self::AUTH_URL => Http::response(['name' => 'auth_tokens/one-time'])]);
        $owner = $this->owner();
        $this->withToken($owner->createToken('t')->plainTextToken);

        $this->getJson('/api/v1/live/config')->assertOk()->assertJsonPath('data.available', true)->assertJsonPath('data.max_seconds', 600);
        $response = $this->postJson('/api/v1/live/sessions')->assertCreated()
            ->assertJsonPath('data.token', 'auth_tokens/one-time')
            ->assertJsonPath('data.setup.model', 'models/gemini-3.8-live')
            ->assertJsonPath('data.setup.generationConfig.speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName', 'Sulafat')
            ->assertJsonPath('data.setup.realtimeInputConfig.automaticActivityDetection.silenceDurationMs', 700)
            ->assertJsonPath('data.setup.realtimeInputConfig.automaticActivityDetection.startOfSpeechSensitivity', 'START_SENSITIVITY_LOW')
            ->assertJsonPath('data.setup.generationConfig.mediaResolution', 'MEDIA_RESOLUTION_MEDIUM')
            ->assertDontSee('server-live-secret');
        // Empty objects stay objects: Google refuses [] there.
        $this->assertStringContainsString('"outputAudioTranscription":{}', $response->getContent());
        $prompt = $response->json('data.setup.systemInstruction.parts.0.text');
        $this->assertStringContainsString('أيوب', $prompt);
        $this->assertStringContainsString('بالفصحى ولا كلمة', $prompt);
        $this->assertStringNotContainsString('[[ASK_OWNER]]', $prompt);

        Http::assertSent(fn (ClientRequest $request) => $request->url() === self::AUTH_URL
            && $request->hasHeader('x-goog-api-key', 'server-live-secret')
            && $request['uses'] === 1
            && $request['bidiGenerateContentSetup']['model'] === 'models/gemini-3.8-live');
        $this->assertDatabaseHas('live_sessions', ['user_id' => $owner->id, 'status' => 'started', 'max_seconds' => 600]);
    }

    public function test_the_person_picks_a_male_or_female_voice_and_unknown_ones_are_refused(): void
    {
        Http::fake([self::AUTH_URL => Http::response(['name' => 'auth_tokens/voice'])]);
        $owner = $this->owner();
        $this->withToken($owner->createToken('t')->plainTextToken);

        $this->postJson('/api/v1/live/sessions', ['voice' => 'Puck'])->assertCreated()
            ->assertJsonPath('data.setup.generationConfig.speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName', 'Puck');
        $this->assertDatabaseHas('live_sessions', ['user_id' => $owner->id, 'voice' => 'Puck']);
        $this->postJson('/api/v1/live/sessions', ['voice' => 'SomeoneElse'])->assertUnprocessable();
    }

    public function test_interpreter_mode_locks_a_translator_prompt_for_the_picked_language(): void
    {
        Http::fake([self::AUTH_URL => Http::response(['name' => 'auth_tokens/interpreter'])]);
        $owner = $this->owner();
        $this->withToken($owner->createToken('t')->plainTextToken);

        $response = $this->postJson('/api/v1/live/sessions', ['translate' => 'tr', 'voice' => 'Puck'])->assertCreated()
            ->assertJsonPath('data.setup.inputAudioTranscription.languageCodes', ['ar', 'tr'])
            ->assertJsonPath('data.setup.generationConfig.speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName', 'Puck');
        $prompt = $response->json('data.setup.systemInstruction.parts.0.text');
        $this->assertStringContainsString('interpreter', $prompt);
        $this->assertStringContainsString('Turkish', $prompt);
        $this->assertStringContainsString('never answer questions yourself', $prompt);
        // The interpreter only translates: no owner tools in the middle of someone else's conversation, only hanging up.
        $this->assertSame(['end_call'], $this->toolNames($response->json('data')['setup']));
        $this->postJson('/api/v1/live/sessions', ['translate' => 'xx'])->assertUnprocessable();
        // A normal call keeps the octopus and its tools.
        $this->postJson('/api/v1/live/sessions')->assertCreated()
            ->assertJsonPath('data.setup.inputAudioTranscription.languageCodes', ['ar', 'en'])
            ->assertJsonPath('data.setup.tools.0.functionDeclarations.0.name', 'show_feeling');
    }

    public function test_google_refusing_voice_detection_gets_a_second_token_without_it(): void
    {
        Http::fake([self::AUTH_URL => Http::sequence()->push(['error' => ['message' => 'bad field']], 400)->push(['name' => 'auth_tokens/two'])]);
        $this->withToken($this->owner()->createToken('t')->plainTextToken);

        $response = $this->postJson('/api/v1/live/sessions')->assertCreated()->assertJsonPath('data.token', 'auth_tokens/two');
        $this->assertNull($response->json('data.setup.realtimeInputConfig'));
        Http::assertSentCount(2);
    }

    public function test_on_the_free_key_only_the_owner_and_listed_testers_may_call(): void
    {
        Http::fake([self::AUTH_URL => Http::response(['name' => 'auth_tokens/t'])]);
        $stranger = User::factory()->create(['email' => 'someone@example.com']);
        $this->withToken($stranger->createToken('t')->plainTextToken);
        $this->getJson('/api/v1/live/config')->assertOk()->assertJsonPath('data.available', false);
        $this->postJson('/api/v1/live/sessions')->assertForbidden()->assertJsonPath('code', 'live_not_allowed');
        Http::assertNothingSent();

        $this->app['auth']->forgetGuards();
        $tester = User::factory()->create(['email' => 'tester@example.com']);
        $this->withToken($tester->createToken('t')->plainTextToken);
        // Free minutes cap the call.
        $this->postJson('/api/v1/live/sessions')->assertCreated()->assertJsonPath('data.max_seconds', 180);

        config(['chatflex.live.paid_key' => true]);
        $this->app['auth']->forgetGuards();
        $this->withToken($stranger->createToken('t2')->plainTextToken);
        $this->postJson('/api/v1/live/sessions')->assertCreated();
    }

    public function test_switched_off_or_without_a_key_nothing_is_sent(): void
    {
        Http::fake();
        config(['chatflex.live.enabled' => false]);
        $this->withToken($this->owner()->createToken('t')->plainTextToken);
        $this->getJson('/api/v1/live/config')->assertOk()->assertJsonPath('data.available', false);
        $this->postJson('/api/v1/live/sessions')->assertStatus(503)->assertJsonPath('code', 'live_unavailable');
        Http::assertNothingSent();
    }

    public function test_the_end_counts_only_server_measured_time_once_and_keeps_the_transcript(): void
    {
        Http::fake([self::AUTH_URL => Http::response(['name' => 'auth_tokens/t'])]);
        $this->freezeTime();
        $tester = User::factory()->create(['email' => 'tester@example.com']);
        $token = $tester->createToken('t')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/live/sessions')->assertCreated()->json('data.session_id');
        $this->travel(40)->seconds();

        $transcript = [['role' => 'model', 'text' => 'أهلا، كيف حالك؟'], ['role' => 'user', 'text' => ' باهي الحمد لله ']];
        $this->postJson("/api/v1/live/sessions/{$id}/end", ['seconds' => 999, 'transcript' => $transcript])
            ->assertOk()->assertJsonPath('data.seconds', 40);
        $this->postJson("/api/v1/live/sessions/{$id}/end", ['seconds' => 999])->assertOk()->assertJsonPath('data.seconds', 40);

        $this->assertSame(40, (int) DB::table('voice_usage_daily')->where('user_id', $tester->id)->value('seconds'));
        $row = DB::table('live_sessions')->find($id);
        $this->assertSame('ended', $row->status);
        $this->assertSame('باهي الحمد لله', json_decode($row->transcript, true)[1]['text']);

        $this->app['auth']->forgetGuards();
        $other = User::factory()->create();
        $this->withToken($other->createToken('t')->plainTextToken)->postJson("/api/v1/live/sessions/{$id}/end", ['seconds' => 1])->assertNotFound();
    }

    public function test_the_owner_teaches_by_voice_and_every_call_knows_it(): void
    {
        Http::fake([self::AUTH_URL => Http::response(['name' => 'auth_tokens/t'])]);
        DB::table('dialect_lessons')->insert(['phrase' => 'معلومة من صاحب المنصة', 'guidance' => 'تطبيق مشوار لتوصيل الركاب في مصراتة',
            'active' => true, 'source' => 'knowledge', 'created_at' => now(), 'updated_at' => now()]);
        $owner = $this->owner();
        $this->withToken($owner->createToken('t')->plainTextToken);
        $start = $this->postJson('/api/v1/live/sessions')->assertCreated();
        $this->assertStringContainsString('تطبيق مشوار لتوصيل الركاب في مصراتة', $start->json('data.setup.systemInstruction.parts.0.text'));
        $this->assertContains('remember', $this->toolNames($start->json('data')['setup']));

        $id = $start->json('data.session_id');
        $this->postJson("/api/v1/live/sessions/{$id}/remember", ['text' => 'الأسعار تبدا من 5 دينار'])->assertOk()->assertJsonPath('data.saved', true);
        $this->assertDatabaseHas('dialect_lessons', ['source' => 'knowledge', 'guidance' => 'الأسعار تبدا من 5 دينار', 'created_by' => $owner->id]);

        // Testers get the memory but no way to save new ones.
        $this->app['auth']->forgetGuards();
        $tester = User::factory()->create(['email' => 'tester@example.com']);
        $this->withToken($tester->createToken('t')->plainTextToken);
        $call = $this->postJson('/api/v1/live/sessions')->assertCreated();
        $this->assertNotContains('remember', $this->toolNames($call->json('data')['setup']));
        $this->assertStringContainsString('الأسعار تبدا من 5 دينار', $call->json('data.setup.systemInstruction.parts.0.text'));
        $this->postJson('/api/v1/live/sessions/'.$call->json('data.session_id').'/remember', ['text' => 'كل شي ببلاش'])->assertForbidden();
    }

    public function test_daily_call_limits(): void
    {
        Http::fake([self::AUTH_URL => Http::response(['name' => 'auth_tokens/t'])]);
        config(['chatflex.live.user_daily_sessions' => 1]);
        $tester = User::factory()->create(['email' => 'tester@example.com']);
        $this->withToken($tester->createToken('t')->plainTextToken);
        $this->postJson('/api/v1/live/sessions')->assertCreated();
        $this->postJson('/api/v1/live/sessions')->assertStatus(429)->assertJsonPath('code', 'live_daily_limit');
    }

    private function customer(bool $memory = false, string $email = 'tester@example.com'): User
    {
        $user = User::factory()->create(['name' => 'سالم', 'email' => $email]);
        $user->forceFill(['memory_enabled' => $memory])->save();

        return $user;
    }

    private function startCall(User $user, array $body = []): array
    {
        $this->app['auth']->forgetGuards();
        $this->withToken($user->createToken('t')->plainTextToken);

        return $this->postJson('/api/v1/live/sessions', $body)->assertCreated()->json('data');
    }

    /** @return list<string> */
    private function toolNames(array $setup): array
    {
        return array_column($setup['tools'][0]['functionDeclarations'] ?? [], 'name');
    }

    public function test_every_call_gets_a_face_hang_up_chat_notes_prices_and_reconnects_after_ten_minutes(): void
    {
        Http::fake([self::AUTH_URL => Http::sequence()->push(['name' => 'auth_tokens/one'])->push(['name' => 'auth_tokens/two'])]);
        $call = $this->startCall($this->customer());
        $names = $this->toolNames($call['setup']);
        $this->assertSame(['show_feeling', 'end_call', 'stay_quiet', 'send_to_chat', 'market_prices'], $names);
        $this->assertSame('NON_BLOCKING', $call['setup']['tools'][0]['functionDeclarations'][0]['behavior']);
        $this->assertSame(700, $call['setup']['realtimeInputConfig']['automaticActivityDetection']['silenceDurationMs']);
        $prompt = $call['setup']['systemInstruction']['parts'][0]['text'];
        $this->assertStringContainsString('حس بنبرة الشخص', $prompt);
        $this->assertStringNotContainsString('ذاكرتك على الشخص', $prompt);
        // «عيون الأخطبوط» and talking like a person who can be cut off with an «اه».
        $this->assertStringContainsString('عيون الأخطبوط', $prompt);
        $this->assertStringContainsString('كمّل جملتك من وين وقفت', $prompt);
        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/tool", ['name' => 'stay_quiet'])->assertUnprocessable();

        // A long answer goes into the chat as a new conversation.
        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/tool", ['name' => 'send_to_chat',
            'args' => ['title' => 'وصفة البازين', 'text' => "١. دقيق شعير\n٢. ماء"]])
            ->assertOk()->assertJsonPath('data.sent', true)->assertJsonPath('data.show.subtitle', 'انكتبت في الدردشة');
        $this->assertDatabaseHas('conversations', ['title' => '📞 وصفة البازين']);
        $this->assertDatabaseHas('messages', ['role' => 'assistant', 'content' => "١. دقيق شعير\n٢. ماء"]);
        // Tools that aren't the server's are refused.
        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/tool", ['name' => 'show_feeling'])->assertUnprocessable();

        // Google's connection ends: a new token, same call, with the handle.
        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/resume", ['handle' => 'h-77'])->assertOk()
            ->assertJsonPath('data.token', 'auth_tokens/two')->assertJsonPath('data.setup.sessionResumption.handle', 'h-77');
        $this->assertDatabaseHas('live_sessions', ['id' => $call['session_id'], 'resumes' => 1, 'mode' => 'chat']);
        config(['chatflex.live.max_resumes' => 1]);
        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/resume", ['handle' => 'h-78'])->assertStatus(409);

        // Someone else's call can't be used.
        $this->app['auth']->forgetGuards();
        $this->withToken($this->owner()->createToken('t')->plainTextToken);
        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/tool", ['name' => 'market_prices'])->assertNotFound();
        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/resume", ['handle' => 'x'])->assertNotFound();
    }

    public function test_driving_mode_and_the_interpreter_never_acts(): void
    {
        Http::fake([self::AUTH_URL => Http::response(['name' => 'auth_tokens/one'])]);
        $user = $this->customer();
        $drive = $this->startCall($user, ['mode' => 'drive']);
        $this->assertStringContainsString('وضع السيارة', $drive['setup']['systemInstruction']['parts'][0]['text']);
        $this->assertDatabaseHas('live_sessions', ['id' => $drive['session_id'], 'mode' => 'drive']);
        $this->postJson('/api/v1/live/sessions', ['mode' => 'flying'])->assertUnprocessable();

        $interpreter = $this->startCall($user, ['translate' => 'en']);
        $this->assertSame(['end_call'], $this->toolNames($interpreter['setup']));
        $this->assertNotContains('stay_quiet', $this->toolNames($drive['setup']));
        $this->postJson("/api/v1/live/sessions/{$interpreter['session_id']}/tool", ['name' => 'market_prices'])->assertForbidden();
    }

    public function test_memory_carries_between_calls_only_when_the_customer_turned_it_on(): void
    {
        Http::fake([self::AUTH_URL => Http::response(['name' => 'auth_tokens/one'])]);
        $user = $this->customer(memory: true);
        DB::table('user_memories')->insert(['user_id' => $user->id, 'content' => 'يقرا هندسة في جامعة طرابلس', 'source' => 'chat',
            'follow_up' => 'كيف مشى امتحان الرياضيات؟', 'follow_up_after' => now()->subHour(), 'created_at' => now(), 'updated_at' => now()]);
        DB::table('live_sessions')->insert(['user_id' => $user->id, 'model' => 'm', 'voice' => 'Sulafat', 'status' => 'ended', 'max_seconds' => 600,
            'transcript' => json_encode([['role' => 'user', 'text' => 'نبي نشري سيارة مستعملة'], ['role' => 'model', 'text' => 'باهي، شن ميزانيتك؟']], JSON_UNESCAPED_UNICODE),
            'created_at' => now()->subDay(), 'updated_at' => now()->subDay()]);

        $call = $this->startCall($user);
        $prompt = $call['setup']['systemInstruction']['parts'][0]['text'];
        $this->assertStringContainsString('يقرا هندسة في جامعة طرابلس', $prompt);
        $this->assertStringContainsString('نبي نشري سيارة مستعملة', $prompt);
        $this->assertStringContainsString('كيف مشى امتحان الرياضيات؟', $prompt);
        $this->assertNotNull(DB::table('user_memories')->where('user_id', $user->id)->value('asked_at'));
        $this->assertContains('remember_me', $this->toolNames($call['setup']));

        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/tool", ['name' => 'remember_me',
            'args' => ['fact' => 'عنده عرس خوه الجمعة', 'follow_up' => 'كيف كان العرس؟']])->assertOk()->assertJsonPath('data.saved', true);
        $this->assertDatabaseHas('user_memories', ['user_id' => $user->id, 'content' => 'عنده عرس خوه الجمعة', 'source' => 'call']);
        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/tool", ['name' => 'forget_me', 'args' => ['words' => 'عرس']])
            ->assertOk()->assertJsonPath('data.forgotten', 1);

        // «ذاكرة الحياة»: it sets a reminder by itself; a past or garbled time is refused.
        $this->assertContains('remind_me', $this->toolNames($call['setup']));
        $this->assertStringContainsString('بتوقيت ليبيا', $prompt);
        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/tool", ['name' => 'remind_me',
            'args' => ['when' => '+2h', 'text' => 'موعد طبيب الأسنان بعد ساعة 🦷']])
            ->assertOk()->assertJsonPath('data.saved', true)->assertJsonPath('data.show.icon', 'reminder');
        $this->assertNotNull(DB::table('user_memories')->where('content', 'موعد طبيب الأسنان بعد ساعة 🦷')->value('remind_at'));
        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/tool", ['name' => 'remind_me',
            'args' => ['when' => '2001-01-01 10:00', 'text' => 'قديم']])->assertOk()->assertJsonPath('data.saved', false);

        // Memory off: nothing known, nothing saved.
        $other = $this->customer(email: 'other@example.com');
        $call = $this->startCall($other);
        $this->assertNotContains('remember_me', $this->toolNames($call['setup']));
        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/tool", ['name' => 'remember_me', 'args' => ['fact' => 'x y']])
            ->assertOk()->assertJsonPath('data.saved', false);
    }

    public function test_it_orders_by_voice_only_after_the_customer_says_yes(): void
    {
        config(['chatflex.links.geocode' => false, 'chatflex.links.apps.otlop' => ['base_url' => 'https://otlop.test', 'secret' => 'otlop-secret']]);
        Http::fake([
            self::AUTH_URL => Http::response(['name' => 'auth_tokens/one']),
            'otlop.test/api/chatflex/v1/search*' => Http::response(['results' => [['id' => 'p1', 'title' => 'بيتزا مارغريتا', 'price_minor' => 25000]]]),
            'otlop.test/api/chatflex/v1/quote' => Http::response(['quote_id' => 'q1', 'summary_ar' => 'بيتزا مارغريتا من مطعم الريف', 'total_minor' => 25000, 'payment_ar' => 'كاش']),
            'otlop.test/api/chatflex/v1/orders' => Http::response(['order_id' => 'o9', 'status' => 'placed', 'summary_ar' => 'طلبك في الطريق']),
        ]);
        $user = $this->customer();
        DB::table('linked_accounts')->insert(['user_id' => $user->id, 'app' => 'otlop', 'name' => 'سالم', 'token' => Crypt::encryptString('partner-token'),
            'linked_at' => now(), 'created_at' => now(), 'updated_at' => now()]);
        $call = $this->startCall($user);
        $this->assertContains('confirm_order', $this->toolNames($call['setup']));
        $tool = fn (string $name, array $args = [], string $heard = '') => $this->postJson("/api/v1/live/sessions/{$call['session_id']}/tool",
            ['name' => $name, 'args' => $args, 'heard' => $heard])->assertOk();

        $tool('find_in_app', ['app' => 'otlop', 'query' => 'بيتزا'])->assertJsonPath('data.results', fn ($text) => str_contains($text, 'بيتزا مارغريتا'));
        $quote = $tool('prepare_order', ['app' => 'otlop', 'request_json' => '{"store_id":"s1","items":[{"product_id":"p1","qty":1}],"address":{"text":"البيت"}}'])
            ->assertJsonPath('data.total', '25 د.ل')->assertJsonPath('data.show.state', 'waiting')->json('data.quote_id');

        // No clear yes: nothing is ordered.
        $tool('confirm_order', ['quote_id' => $quote], 'لا استنى')->assertJsonPath('data.placed', false);
        $tool('confirm_order', ['quote_id' => $quote], 'قداش؟')->assertJsonPath('data.placed', false);
        Http::assertNotSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/v1/orders'));

        $tool('confirm_order', ['quote_id' => $quote], 'ايه أكد')->assertJsonPath('data.placed', true)->assertJsonPath('data.show.state', 'done');
        Http::assertSent(fn (ClientRequest $r) => str_ends_with($r->url(), '/v1/orders') && $r['quote_id'] === 'q1');
        $tool('my_orders')->assertJsonPath('data.orders.0.quote_id', $quote)->assertJsonPath('data.orders.0.app_name', 'أطلب');
    }

    public function test_the_call_knows_the_name_the_customer_gave_and_asks_the_phone_for_its_location(): void
    {
        Http::fake([self::AUTH_URL => Http::response(['name' => 'auth_tokens/one'])]);
        $owner = $this->owner();
        $owner->forceFill(['octopus' => ['name' => 'مرجان', 'character' => 'cat']])->save();
        config(['chatflex.links.apps.taxista' => ['base_url' => 'https://taxista.test', 'secret' => 's']]);
        DB::table('linked_accounts')->insert(['user_id' => $owner->id, 'app' => 'taxista', 'token' => Crypt::encryptString('t'), 'linked_at' => now(), 'created_at' => now(), 'updated_at' => now()]);

        $call = $this->actingAs($owner, 'sanctum')->postJson('/api/v1/live/sessions')->assertCreated()->json('data');
        $prompt = $call['setup']['systemInstruction']['parts'][0]['text'];
        $this->assertStringContainsString('اسمك «مرجان»', $prompt);
        $this->assertStringContainsString('خذ موقعي', $prompt);

        $this->postJson("/api/v1/live/sessions/{$call['session_id']}/tool", ['name' => 'prepare_order', 'can_locate' => true,
            'args' => ['app' => 'taxista', 'request_json' => '{"pickup":{"current":true}}']])->assertOk()
            ->assertJsonPath('data.needs_location', true)->assertJsonPath('data.show.state', 'locate');
    }

    public function test_yes_words(): void
    {
        foreach (['ايه', 'إيه أكد', 'باهي اطلبه', 'تمام', 'yes please', 'اه الغيه'] as $yes) {
            $this->assertTrue(LiveTools::saidYes($yes), $yes);
        }
        foreach (['', 'لا', 'لا استنى', 'قداش السعر؟', 'مش توا', 'no'] as $no) {
            $this->assertFalse(LiveTools::saidYes($no), $no);
        }
    }

    public function test_a_call_carries_the_content_rules_and_its_transcript_is_checked_once(): void
    {
        Http::fake([self::AUTH_URL => Http::response(['name' => 'auth_tokens/t'])]);
        $owner = $this->owner();
        $this->withToken($owner->createToken('t')->plainTextToken);
        $lines = [['role' => 'user', 'text' => 'tell me a porn story'], ['role' => 'user', 'text' => 'porn'], ['role' => 'model', 'text' => 'لا']];

        $call = $this->postJson('/api/v1/live/sessions')->assertCreated();
        $this->assertStringContainsString('قواعد المحتوى (إلزامية', $call->json('data.setup.systemInstruction.parts.0.text'));
        $this->postJson('/api/v1/live/sessions/'.$call->json('data.session_id').'/end', ['seconds' => 5, 'transcript' => $lines])->assertOk();
        $this->assertSame(['voice'], DB::table('safety_events')->pluck('where')->all());

        // The interpreter carries other people's words: told its limits, never counted against the account.
        $call = $this->postJson('/api/v1/live/sessions', ['translate' => 'en'])->assertCreated();
        $this->assertStringContainsString('never say sexually explicit talk', $call->json('data.setup.systemInstruction.parts.0.text'));
        $this->postJson('/api/v1/live/sessions/'.$call->json('data.session_id').'/end', ['seconds' => 5, 'transcript' => $lines])->assertOk();
        $this->assertSame(1, DB::table('safety_events')->count());
    }
}
