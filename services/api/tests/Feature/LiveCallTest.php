<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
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
            ->assertJsonPath('data.setup.realtimeInputConfig.automaticActivityDetection.silenceDurationMs', 800)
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
        // The interpreter only translates: no owner tools in the middle of someone else's conversation.
        $this->assertNull($response->json('data.setup.tools'));
        $this->postJson('/api/v1/live/sessions', ['translate' => 'xx'])->assertUnprocessable();
        // A normal call keeps the octopus and its tools.
        $this->postJson('/api/v1/live/sessions')->assertCreated()
            ->assertJsonPath('data.setup.inputAudioTranscription.languageCodes', ['ar', 'en'])
            ->assertJsonPath('data.setup.tools.0.functionDeclarations.0.name', 'remember');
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
        $this->assertSame('remember', $start->json('data.setup.tools.0.functionDeclarations.0.name'));

        $id = $start->json('data.session_id');
        $this->postJson("/api/v1/live/sessions/{$id}/remember", ['text' => 'الأسعار تبدا من 5 دينار'])->assertOk()->assertJsonPath('data.saved', true);
        $this->assertDatabaseHas('dialect_lessons', ['source' => 'knowledge', 'guidance' => 'الأسعار تبدا من 5 دينار', 'created_by' => $owner->id]);

        // Testers get the memory but no way to save new ones.
        $this->app['auth']->forgetGuards();
        $tester = User::factory()->create(['email' => 'tester@example.com']);
        $this->withToken($tester->createToken('t')->plainTextToken);
        $call = $this->postJson('/api/v1/live/sessions')->assertCreated();
        $this->assertNull($call->json('data.setup.tools'));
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
}
