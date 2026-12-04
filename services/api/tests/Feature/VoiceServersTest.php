<?php

namespace Tests\Feature;

use App\Domains\Ai\Speech\ChatterboxSpeech;
use App\Domains\Ai\Speech\GeminiSpeech;
use App\Domains\Billing\Wallet;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class VoiceServersTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const GPU = 'https://gpu.example.test';

    private const CPU_A = 'http://127.0.0.1:8077';

    private const CPU_B = 'https://voice2.example.test';

    protected function setUp(): void
    {
        parent::setUp();
        config([
            'chatflex.speech.provider' => 'chatterbox',
            'chatflex.speech.chatterbox.url' => self::GPU,
            'chatflex.speech.chatterbox.standard_urls' => self::CPU_A.', '.self::CPU_B.', http://not-secure.example.test',
            'chatflex.speech.chatterbox.token' => str_repeat('t', 32),
            'chatflex.speech.free_voice_seconds' => 600,
        ]);
        Http::preventStrayRequests();
    }

    private function wav(): string
    {
        $data = str_repeat("\0\0", 2400);

        return 'RIFF'.pack('V', 36 + strlen($data)).'WAVEfmt '.pack('VvvVVvv', 16, 1, 1, 24000, 48000, 2, 16).'data'.pack('V', strlen($data)).$data;
    }

    /** @return list<string> the servers asked, in order */
    private function speak(User $user): array
    {
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $reply = $conversation->messages()->create(['role' => 'assistant', 'content' => 'أهلا بيك']);
        $this->app['auth']->forgetGuards(); // a new account in the same test
        $this->withToken($user->createToken('test')->plainTextToken)
            ->postJson("/api/v1/conversations/{$conversation->id}/messages/{$reply->id}/speech", ['consent_version' => 1])->assertOk();

        return Http::recorded()->map(fn ($pair) => str_replace('/synthesize', '', $pair[0]->url()))->values()->all();
    }

    public function test_plan_minutes_use_the_gpu_and_free_minutes_use_the_free_servers(): void
    {
        Http::fake(['*' => Http::response($this->wav())]);
        $paying = User::factory()->create();
        $planId = DB::table('plans')->insertGetId(['code' => 'm', 'name_ar' => 'شهري', 'name_en' => 'Monthly', 'price_minor' => 1000,
            'currency' => 'LYD', 'period_days' => 30, 'message_units' => 100, 'voice_minutes' => 10, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        DB::transaction(fn () => app(Wallet::class)->grant($paying->id, DB::table('plans')->find($planId), 'manual', 'test', null));

        $this->assertSame([self::GPU], $this->speak($paying));
        $this->app['auth']->forgetGuards();
        $this->withToken($paying->createToken('t')->plainTextToken)->getJson('/api/v1/voice/config')->assertJsonPath('data.tier', 'premium');

        $asked = $this->speak(User::factory()->create());
        $this->assertCount(2, $asked);
        $this->assertContains($asked[1], [self::CPU_A, self::CPU_B]);
    }

    public function test_free_servers_take_turns(): void
    {
        $speech = app(ChatterboxSpeech::class)->forTier('standard');
        $first = $speech->servers();
        $second = $speech->servers();
        $this->assertEqualsCanonicalizing([self::CPU_A, self::CPU_B], $first);
        $this->assertSame(array_reverse($first), $second);
        $this->assertSame(self::GPU, app(ChatterboxSpeech::class)->forTier('premium')->servers()[0]);
    }

    public function test_a_busy_or_unreachable_server_hands_the_reply_to_the_next(): void
    {
        Http::fake([
            self::GPU.'/*' => Http::failedConnection(),
            self::CPU_A.'/*' => Http::response(['detail' => 'busy'], 503),
            self::CPU_B.'/*' => Http::response($this->wav()),
        ]);
        $audio = app(ChatterboxSpeech::class)->forTier('premium')->render('أهلا');
        $this->assertStringStartsWith('RIFF', $audio);
        $this->assertSame(self::GPU.'/synthesize', Http::recorded()->first()[0]->url());
        $this->assertSame(self::CPU_B.'/synthesize', Http::recorded()->last()[0]->url());
    }

    public function test_gives_up_when_every_free_server_is_busy_or_down(): void
    {
        Http::fake([
            self::GPU.'/*' => Http::response($this->wav()),
            self::CPU_A.'/*' => Http::response(['detail' => 'busy'], 503),
            self::CPU_B.'/*' => Http::failedConnection(),
        ]);
        try {
            app(ChatterboxSpeech::class)->forTier('standard')->render('أهلا');
            $this->fail('Expected the voice to fail.');
        } catch (\RuntimeException) {
        }
        // The free tier never spends the GPU.
        Http::assertNotSent(fn (ClientRequest $request) => str_starts_with($request->url(), self::GPU));
        Http::assertSentCount(2);
    }

    public function test_a_server_that_said_busy_is_tried_last_for_a_while(): void
    {
        config(['chatflex.speech.chatterbox.standard_urls' => self::CPU_A.','.self::CPU_B]);
        Http::fake([self::CPU_A.'/*' => Http::response(['detail' => 'busy'], 503), self::CPU_B.'/*' => Http::response($this->wav())]);
        $speech = app(ChatterboxSpeech::class)->forTier('standard');
        foreach (range(1, 4) as $ignored) {
            $speech->render('أهلا');
        }
        $this->assertSame(1, Http::recorded()->filter(fn ($pair) => $pair[0]->url() === self::CPU_A.'/synthesize')->count());
        Http::assertSent(fn (ClientRequest $request) => $request->hasHeader('Authorization', 'Bearer '.str_repeat('t', 32)));
    }

    public function test_without_free_servers_free_accounts_use_the_phone_voice_and_the_gpu_is_kept_for_plans(): void
    {
        config(['chatflex.speech.chatterbox.standard_urls' => '']);
        $free = User::factory()->create();
        $this->withToken($free->createToken('t')->plainTextToken)->getJson('/api/v1/voice/config')
            ->assertOk()->assertJsonPath('data.available', false)->assertJsonPath('data.allowance.blocked', false);
        $this->assertSame([], app(ChatterboxSpeech::class)->forTier('standard')->servers());

        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->app['auth']->forgetGuards();
        $this->withToken($owner->createToken('t')->plainTextToken)->getJson('/api/v1/voice/config')
            ->assertOk()->assertJsonPath('data.available', true)->assertJsonPath('data.tier', 'premium');
    }

    public function test_gemini_for_everyone_and_the_gpu_voice_for_plan_minutes(): void
    {
        config([
            'chatflex.speech.provider' => 'gemini',
            'chatflex.speech.premium_provider' => 'chatterbox',
            'chatflex.speech.gemini.free_project_confirmed' => true,
            'chatflex.speech.gemini.key' => 'server-speech-secret',
        ]);
        $pcm = ['candidates' => [['content' => ['parts' => [['inlineData' => ['mimeType' => 'audio/L16;codec=pcm;rate=24000', 'data' => base64_encode(str_repeat("\0\0", 2400))]]]]]]];
        Http::fake([GeminiSpeech::ENDPOINT => Http::response($pcm), self::GPU.'/*' => Http::response($this->wav())]);
        $paying = User::factory()->create();
        $planId = DB::table('plans')->insertGetId(['code' => 'm', 'name_ar' => 'شهري', 'name_en' => 'Monthly', 'price_minor' => 1000,
            'currency' => 'LYD', 'period_days' => 30, 'message_units' => 100, 'voice_minutes' => 10, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        DB::transaction(fn () => app(Wallet::class)->grant($paying->id, DB::table('plans')->find($planId), 'manual', 'test', null));

        $this->assertSame([self::GPU], $this->speak($paying));
        $free = User::factory()->create();
        $this->assertSame([self::GPU, GeminiSpeech::ENDPOINT], $this->speak($free));
        $this->app['auth']->forgetGuards();
        $this->withToken($free->createToken('t')->plainTextToken)->getJson('/api/v1/voice/config')
            ->assertJsonPath('data.available', true)->assertJsonPath('data.provider', 'gemini');
    }

    public function test_gemini_moves_to_the_lighter_model_when_the_free_limit_is_hit(): void
    {
        config(['chatflex.speech.gemini.free_project_confirmed' => true, 'chatflex.speech.gemini.key' => 'server-speech-secret']);
        $pcm = ['candidates' => [['content' => ['parts' => [['inlineData' => ['mimeType' => 'audio/L16;codec=pcm;rate=24000', 'data' => base64_encode(str_repeat("\0\0", 2400))]]]]]]];
        Http::fake([
            GeminiSpeech::ENDPOINT => Http::response(['error' => ['code' => 429]], 429),
            GeminiSpeech::FALLBACK_ENDPOINT => Http::response($pcm),
        ]);
        $speech = app(GeminiSpeech::class);
        $this->assertStringStartsWith('RIFF', $speech->render('أهلا'));
        $this->assertStringStartsWith('RIFF', $speech->render('أهلا'));
        // The limited model is skipped for a minute instead of asked every time.
        $this->assertSame(1, Http::recorded()->filter(fn ($pair) => $pair[0]->url() === GeminiSpeech::ENDPOINT)->count());
        $this->assertSame(2, Http::recorded()->filter(fn ($pair) => $pair[0]->url() === GeminiSpeech::FALLBACK_ENDPOINT)->count());
        Http::assertSent(fn (ClientRequest $request) => str_contains($request['contents'][0]['parts'][0]['text'], 'Libyan'));
    }

    public function test_when_both_gemini_models_are_limited_the_reply_fails_without_more_calls(): void
    {
        config(['chatflex.speech.gemini.free_project_confirmed' => true, 'chatflex.speech.gemini.key' => 'server-speech-secret']);
        Http::fake(['*' => Http::response(['error' => ['code' => 429]], 429)]);
        $speech = app(GeminiSpeech::class);
        foreach (range(1, 2) as $ignored) {
            try {
                $speech->render('أهلا');
                $this->fail('Expected the voice to fail.');
            } catch (\RuntimeException) {
            }
        }
        Http::assertSentCount(2);
    }
}
