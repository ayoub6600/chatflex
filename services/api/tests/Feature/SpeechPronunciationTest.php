<?php

namespace Tests\Feature;

use App\Domains\Ai\Speech\ChatterboxSpeech;
use App\Domains\Ai\Speech\Pronouncer;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class SpeechPronunciationTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const VOICE_URL = 'https://voice.example.test';

    private function owner(): User
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => true])->save();

        return $user;
    }

    private function enableChatterbox(): void
    {
        config([
            'chatflex.speech.provider' => 'chatterbox',
            'chatflex.speech.chatterbox.url' => self::VOICE_URL,
            'chatflex.speech.chatterbox.standard_urls' => self::VOICE_URL,
            'chatflex.speech.chatterbox.token' => str_repeat('t', 32),
            'chatflex.speech.chatterbox.voice' => 'male',
        ]);
    }

    private function wav(): string
    {
        $data = str_repeat("\0\0", 2400);

        return 'RIFF'.pack('V', 36 + strlen($data)).'WAVEfmt '.pack('VvvVVvv', 16, 1, 1, 24000, 48000, 2, 16).'data'.pack('V', strlen($data)).$data;
    }

    public function test_rewrite_swaps_whole_words_only_and_keeps_attached_waw(): void
    {
        $entries = ['شن' => 'شِنْ', 'شن الجو' => 'شِنْ الجَوْ', 'نبي' => 'نِبِّي'];

        $this->assertSame('شِنْ الجَوْ؟ وشِنْ تبي؟ شنطة', Pronouncer::rewrite('شن الجو؟ وشن تبي؟ شنطة', $entries));
        $this->assertSame('نِبِّي نبيها', Pronouncer::rewrite('نبي نبيها', $entries));
        $this->assertSame('بدون تغيير', Pronouncer::rewrite('بدون تغيير', []));
    }

    public function test_only_the_owner_manages_the_dictionary(): void
    {
        $user = User::factory()->create();
        $this->getJson('/admin/api/speech/pronunciations')->assertUnauthorized();
        $this->actingAs($user, 'web')->postJson('/admin/api/speech/pronunciations', ['phrase' => 'شن', 'spoken' => 'شِنْ'])->assertForbidden();
        $this->assertDatabaseCount('speech_pronunciations', 0);
    }

    public function test_owner_adds_edits_and_deletes_pronunciations_and_preview_uses_them(): void
    {
        $this->actingAs($this->owner(), 'web');
        $id = $this->postJson('/admin/api/speech/pronunciations', ['phrase' => '  شن ', 'spoken' => 'شِنْ'])
            ->assertCreated()->assertJsonPath('data.phrase', 'شن')->json('data.id');
        $this->postJson('/admin/api/speech/pronunciations', ['phrase' => 'شن', 'spoken' => 'x'])->assertUnprocessable();
        $this->postJson('/admin/api/speech/preview', ['text' => 'شن الجو؟'])->assertOk()->assertJsonPath('data.spoken', 'شِنْ الجو؟');

        $this->putJson("/admin/api/speech/pronunciations/{$id}", ['phrase' => 'شن', 'spoken' => 'شِنُو'])->assertOk()->assertJsonPath('data.spoken', 'شِنُو');
        $this->postJson('/admin/api/speech/preview', ['text' => 'شن الجو؟'])->assertJsonPath('data.spoken', 'شِنُو الجو؟');

        $this->putJson("/admin/api/speech/pronunciations/{$id}", ['phrase' => 'شن', 'spoken' => 'شِنُو', 'active' => false])->assertOk();
        $this->postJson('/admin/api/speech/preview', ['text' => 'شن الجو؟'])->assertJsonPath('data.spoken', 'شن الجو؟');

        $this->deleteJson("/admin/api/speech/pronunciations/{$id}")->assertOk();
        $this->getJson('/admin/api/speech/pronunciations')->assertOk()->assertJsonCount(0, 'data');
        $this->assertSame(3, DB::table('admin_audit_events')->where('event', 'like', 'speech.pronunciation.%')->where('event', '!=', 'speech.pronunciation.deleted')->count());
    }

    public function test_spoken_replies_use_the_dictionary_and_chatterbox_service(): void
    {
        $this->enableChatterbox();
        DB::table('speech_pronunciations')->insert(['phrase' => 'نقدر', 'spoken' => 'نِقْدِر', 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        Pronouncer::forget();
        Http::preventStrayRequests();
        Http::fake([self::VOICE_URL.'/synthesize' => Http::response($this->wav(), 200, ['Content-Type' => 'audio/wav'])]);
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $reply = $conversation->messages()->create(['role' => 'assistant', 'content' => 'مبروك! **نقدر** نساعدك.']);

        $this->withToken($user->createToken('test')->plainTextToken);
        $this->getJson('/api/v1/voice/config')->assertOk()->assertJsonPath('data.provider', 'chatterbox')->assertJsonPath('data.voice', 'male')->assertDontSee(str_repeat('t', 32));
        $this->postJson("/api/v1/conversations/{$conversation->id}/messages/{$reply->id}/speech", ['consent_version' => 1])
            ->assertOk()->assertHeader('Content-Type', 'audio/wav');

        Http::assertSent(fn (ClientRequest $request) => $request->url() === self::VOICE_URL.'/synthesize'
            && $request->hasHeader('Authorization', 'Bearer '.str_repeat('t', 32))
            && $request['text'] === 'مبروك! نِقْدِر نساعدك.' && $request['voice'] === 'male' && $request['tone'] === 'happy');
        $this->assertSame('مبروك! **نقدر** نساعدك.', $reply->fresh()->content);
    }

    public function test_greeting_is_rendered_again_after_the_dictionary_changes(): void
    {
        Storage::fake('local');
        $this->enableChatterbox();
        Http::preventStrayRequests();
        Http::fake([self::VOICE_URL.'/synthesize' => Http::response($this->wav())]);
        $this->withToken(User::factory()->create()->createToken('test')->plainTextToken);

        $this->get('/api/v1/voice/greeting')->assertOk();
        $this->get('/api/v1/voice/greeting')->assertOk();
        Http::assertSentCount(1);

        DB::table('speech_pronunciations')->insert(['phrase' => 'شن', 'spoken' => 'شِنْ', 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        Pronouncer::forget();
        $this->get('/api/v1/voice/greeting')->assertOk();
        Http::assertSentCount(2);
        Http::assertSent(fn (ClientRequest $request) => str_contains($request['text'], 'شِنْ') && $request['tone'] === 'happy');
    }

    public function test_chatterbox_requires_https_and_a_long_token_and_rejects_non_wav(): void
    {
        $speech = app(ChatterboxSpeech::class);
        config(['chatflex.speech.chatterbox.url' => 'http://voice.example.test', 'chatflex.speech.chatterbox.token' => str_repeat('t', 32)]);
        $this->assertFalse($speech->available());
        config(['chatflex.speech.chatterbox.url' => 'http://127.0.0.1:8077']);
        $this->assertTrue($speech->available());
        config(['chatflex.speech.chatterbox.url' => self::VOICE_URL, 'chatflex.speech.chatterbox.token' => 'short']);
        $this->assertFalse($speech->available());
        $this->enableChatterbox();
        config(['chatflex.speech.chatterbox.voice' => 'robot']);
        $this->assertTrue($speech->available());
        $this->assertSame('female', $speech->voice());
        Http::preventStrayRequests();
        Http::fake([self::VOICE_URL.'/synthesize' => Http::response('{"error":"x"}', 200)]);
        $this->expectException(\RuntimeException::class);
        $speech->render('أهلا');
    }
}
