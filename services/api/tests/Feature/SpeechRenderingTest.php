<?php

namespace Tests\Feature;

use App\Domains\Ai\Speech\AzureSpeech;
use App\Domains\Ai\Speech\GeminiSpeech;
use App\Domains\Ai\Speech\SpeechTone;
use App\Models\Conversation;
use App\Models\Message;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use PHPUnit\Framework\Attributes\DataProvider;
use Tests\TestCase;

class SpeechRenderingTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function enable(): void
    {
        config(['chatflex.speech.provider' => 'gemini', 'chatflex.speech.gemini.free_project_confirmed' => true, 'chatflex.speech.gemini.key' => 'server-speech-secret']);
    }

    private function reply(User $user, string $content = 'أهلًا بك.'): Message
    {
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);

        return $conversation->messages()->create(['role' => 'assistant', 'content' => $content]);
    }

    private function url(Message $reply): string
    {
        return '/api/v1/conversations/'.$reply->conversation_id.'/messages/'.$reply->id.'/speech';
    }

    private function audioResponse(): array
    {
        return ['candidates' => [['content' => ['parts' => [['inlineData' => ['mimeType' => 'audio/L16;codec=pcm;rate=24000', 'data' => base64_encode(str_repeat("\0\0", 4800))]]]]]]];
    }

    public function test_only_the_owner_can_render_saved_assistant_messages_with_explicit_consent(): void
    {
        $this->enable();
        $user = User::factory()->create();
        $reply = $this->reply($user);
        $otherReply = $this->reply(User::factory()->create());
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::response($this->audioResponse())]);
        $this->getJson('/api/v1/voice/config')->assertUnauthorized();
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertUnauthorized();
        $this->withToken($user->createToken('test')->plainTextToken);
        $this->postJson($this->url($otherReply), ['consent_version' => 1])->assertNotFound();
        $this->postJson('/api/v1/conversations/'.$reply->conversation_id.'/messages/'.$otherReply->id.'/speech', ['consent_version' => 1])->assertNotFound();
        $this->postJson($this->url($reply), [])->assertUnprocessable()->assertJsonValidationErrors('consent_version');
        $this->postJson($this->url($reply), ['consent_version' => 2])->assertUnprocessable();
        $this->postJson($this->url($reply), ['consent_version' => 1, 'text' => 'override'])->assertUnprocessable();
        $reply->update(['role' => 'user']);
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertNotFound();
        $this->assertDatabaseCount('speech_renders', 0);
        Http::assertNothingSent();
    }

    public function test_success_is_encrypted_replayed_without_another_call_and_never_exposes_a_key(): void
    {
        $this->freezeTime();
        $this->enable();
        config(['chatflex.speech.account_daily_limit' => 1]);
        $user = User::factory()->create();
        $reply = $this->reply($user);
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::response($this->audioResponse())]);
        $this->withToken($user->createToken('test')->plainTextToken);
        $this->getJson('/api/v1/voice/config')->assertOk()->assertJsonPath('data.available', true)->assertJsonPath('data.voice', 'Fola')->assertDontSee('server-speech-secret');
        $response = $this->postJson($this->url($reply), ['consent_version' => 1])->assertOk()->assertHeader('Content-Type', 'audio/wav')->assertHeader('X-Chatflex-Speech-Replayed', 'false');
        $audio = $response->getContent();
        $this->assertSame('RIFF', substr($audio, 0, 4));
        $this->assertSame('WAVE', substr($audio, 8, 4));
        $this->assertSame(24000, unpack('V', substr($audio, 24, 4))[1]);
        $row = DB::table('speech_renders')->first();
        $this->assertNotSame($audio, $row->audio_ciphertext);
        $this->assertSame($audio, Crypt::decryptString($row->audio_ciphertext));
        $this->assertSame('completed', $row->status);
        $replay = $this->postJson($this->url($reply), ['consent_version' => 1])->assertOk()->assertHeader('X-Chatflex-Speech-Replayed', 'true');
        $this->assertSame($audio, $replay->getContent());
        $this->assertSame(1, DB::table('speech_daily_attempts')->where('scope', 'account')->value('attempts'));
        Http::assertSentCount(1);
        Http::assertSent(fn ($request) => $request->url() === GeminiSpeech::ENDPOINT && $request->hasHeader('x-goog-api-key', 'server-speech-secret')
            && str_ends_with($request['contents'][0]['parts'][0]['text'], "## Transcript:\nأهلًا بك.")
            && $request['generationConfig']['speechConfig']['voiceConfig']['prebuiltVoiceConfig']['voiceName'] === 'Fola');
    }

    public function test_limits_roll_back_the_reservation_and_reset_at_utc_midnight(): void
    {
        $this->travelTo(now('UTC')->setDate(2026, 12, 2)->setTime(23, 59, 59));
        $this->enable();
        config(['chatflex.speech.account_daily_limit' => 1, 'chatflex.speech.platform_daily_limit' => 2]);
        $user = User::factory()->create();
        $first = $this->reply($user);
        $second = $this->reply($user);
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::response($this->audioResponse())]);
        $this->withToken($user->createToken('test')->plainTextToken);
        $this->postJson($this->url($first), ['consent_version' => 1])->assertOk();
        $this->postJson($this->url($second), ['consent_version' => 1])->assertTooManyRequests()->assertJsonPath('code', 'speech_account_limit')->assertHeader('Retry-After', '1');
        $this->assertDatabaseMissing('speech_renders', ['message_id' => $second->id]);
        $this->assertSame(1, DB::table('speech_daily_attempts')->where('scope', 'platform')->value('attempts'));
        $this->travel(1)->seconds();
        $this->postJson($this->url($second), ['consent_version' => 1])->assertOk();
        Http::assertSentCount(2);
    }

    public function test_global_limits_apply_across_accounts_and_pending_work_is_not_resubmitted(): void
    {
        $this->enable();
        config(['chatflex.speech.platform_daily_limit' => 1]);
        $user = User::factory()->create();
        $first = $this->reply($user);
        $other = User::factory()->create();
        $second = $this->reply($other);
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::response($this->audioResponse())]);
        $this->withToken($user->createToken('test')->plainTextToken)->postJson($this->url($first), ['consent_version' => 1])->assertOk();
        Auth::forgetGuards();
        $this->withToken($other->createToken('test')->plainTextToken)->postJson($this->url($second), ['consent_version' => 1])->assertTooManyRequests()->assertJsonPath('code', 'speech_platform_limit');
        $this->assertDatabaseMissing('speech_daily_attempts', ['scope' => 'account', 'scope_id' => $other->id]);
        DB::table('speech_renders')->where('message_id', $first->id)->update(['status' => 'pending', 'audio_ciphertext' => null]);
        Auth::forgetGuards();
        $this->withToken($user->createToken('another')->plainTextToken)->postJson($this->url($first), ['consent_version' => 1])->assertConflict()->assertJsonPath('code', 'speech_pending');
        Http::assertSentCount(1);
    }

    public function test_expired_audio_is_pruned_and_cannot_cause_new_generation(): void
    {
        $this->freezeTime();
        $this->enable();
        $user = User::factory()->create();
        $reply = $this->reply($user);
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::response($this->audioResponse())]);
        $this->withToken($user->createToken('test')->plainTextToken)->postJson($this->url($reply), ['consent_version' => 1])->assertOk();
        $this->travel(15)->minutes();
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertGone()->assertJsonPath('code', 'speech_expired');
        $this->artisan('chatflex:speech-prune')->assertExitCode(0);
        $this->assertDatabaseHas('speech_renders', ['message_id' => $reply->id, 'status' => 'completed', 'audio_ciphertext' => null]);
        Http::assertSentCount(1);
    }

    public function test_disabled_or_missing_key_never_send_requests(): void
    {
        $user = User::factory()->create();
        $reply = $this->reply($user);
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::response($this->audioResponse())]);
        $this->withToken($user->createToken('test')->plainTextToken);
        config(['chatflex.speech.provider' => '']);
        $this->getJson('/api/v1/voice/config')->assertJsonPath('data.available', false);
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertStatus(503);
        $this->enable();
        config(['chatflex.speech.gemini.key' => null]);
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertStatus(503);
        $this->enable();
        config(['chatflex.speech.gemini.free_project_confirmed' => false]);
        $this->getJson('/api/v1/voice/config')->assertJsonPath('data.available', false);
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertStatus(503);
        $this->assertDatabaseCount('speech_renders', 0);
        Http::assertNothingSent();
    }

    public static function badAudio(): array
    {
        return [
            'no audio' => [[]],
            'invalid mime' => [['mimeType' => 'text/plain', 'data' => 'AAAA']],
            'invalid base64' => [['mimeType' => 'audio/L16;rate=24000', 'data' => 'not!base64']],
            'odd PCM' => [['mimeType' => 'audio/L16;rate=24000', 'data' => 'AA==']],
            'unsupported rate' => [['mimeType' => 'audio/L16;rate=99999999', 'data' => 'AAAA']],
            'empty PCM' => [['mimeType' => 'audio/L16;rate=24000', 'data' => '']],
            'not a WAV' => [['mimeType' => 'audio/wav', 'data' => base64_encode(str_repeat('x', 64))]],
            'stereo WAV' => [['mimeType' => 'audio/wav', 'data' => base64_encode('RIFF'.pack('V', 40).'WAVEfmt '.pack('VvvVVvv', 16, 1, 2, 24000, 96000, 4, 16).'data'.pack('V', 4)."\0\0\0\0")]],
        ];
    }

    #[DataProvider('badAudio')]
    public function test_bad_audio_is_failed_once_and_does_not_fall_back(array $data): void
    {
        $this->enable();
        $user = User::factory()->create();
        $reply = $this->reply($user);
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::response(['candidates' => [['content' => ['parts' => [['inlineData' => $data]]]]]])]);
        $this->withToken($user->createToken('test')->plainTextToken);
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertStatus(503)->assertJsonPath('code', 'speech_failed')->assertDontSee('server-speech-secret');
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertConflict()->assertJsonPath('code', 'speech_failed');
        $this->assertDatabaseHas('speech_renders', ['status' => 'failed', 'audio_ciphertext' => null]);
        Http::assertSentCount(1);
    }

    public function test_a_whole_wav_from_the_new_model_is_accepted(): void
    {
        $this->enable();
        $user = User::factory()->create();
        $reply = $this->reply($user);
        $pcm = str_repeat("\1\0", 2400);
        // A LIST chunk before the audio, as real encoders often add.
        $wav = 'RIFF'.pack('V', 0).'WAVEfmt '.pack('VvvVVvv', 16, 1, 1, 24000, 48000, 2, 16)
            .'LIST'.pack('V', 3).'abc'."\0".'data'.pack('V', strlen($pcm)).$pcm;
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::response(['candidates' => [['content' => ['parts' => [['inlineData' => ['mimeType' => 'audio/wav', 'data' => base64_encode($wav)]]]]]]])]);
        $this->withToken($user->createToken('test')->plainTextToken);
        $audio = $this->postJson($this->url($reply), ['consent_version' => 1])->assertOk()->assertHeader('Content-Type', 'audio/wav')->getContent();
        $this->assertSame('WAVE', substr($audio, 8, 4));
        $this->assertSame(24000, unpack('V', substr($audio, 24, 4))[1]);
        $this->assertSame($pcm, substr($audio, 44));
    }

    public function test_network_failure_is_not_retried_and_long_text_never_reaches_provider(): void
    {
        $this->enable();
        $user = User::factory()->create();
        $long = $this->reply($user, str_repeat('ا', 1601));
        $reply = $this->reply($user);
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::failedConnection()]);
        $this->withToken($user->createToken('test')->plainTextToken);
        $this->postJson($this->url($long), ['consent_version' => 1])->assertUnprocessable()->assertJsonPath('code', 'speech_text_too_long');
        $this->assertDatabaseCount('speech_renders', 0);
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertStatus(503);
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertConflict();
        $this->assertDatabaseHas('speech_renders', ['message_id' => $reply->id, 'status' => 'failed']);
        Http::assertSentCount(1);
    }

    private function enableAzure(): void
    {
        config(['chatflex.speech.provider' => 'azure', 'chatflex.speech.azure.key' => 'azure-secret', 'chatflex.speech.azure.region' => 'westeurope']);
    }

    public function test_azure_speaks_with_a_libyan_voice_and_escapes_the_reply(): void
    {
        $this->enableAzure();
        $user = User::factory()->create();
        $reply = $this->reply($user, 'مبروك! **نجحت** <b> & [شوف](https://x.test)');
        $wav = 'RIFF'.pack('V', 436).'WAVEfmt '.str_repeat("\0", 24).str_repeat("\0", 400);
        Http::preventStrayRequests();
        Http::fake(['https://westeurope.tts.speech.microsoft.com/*' => Http::response($wav, 200, ['Content-Type' => 'audio/mpeg'])]);
        $this->withToken($user->createToken('test')->plainTextToken);
        $this->getJson('/api/v1/voice/config')->assertOk()->assertJsonPath('data.available', true)
            ->assertJsonPath('data.provider', 'azure')->assertJsonPath('data.voice', 'ar-LY-ImanNeural')->assertDontSee('azure-secret');
        $response = $this->postJson($this->url($reply), ['consent_version' => 1])->assertOk()->assertHeader('Content-Type', 'audio/wav');
        $this->assertSame($wav, $response->getContent());
        Http::assertSent(function ($request) {
            $body = $request->body();

            return $request->hasHeader('Ocp-Apim-Subscription-Key', 'azure-secret')
                && $request->hasHeader('X-Microsoft-OutputFormat', 'riff-24khz-16bit-mono-pcm')
                && str_contains($body, '<voice name="ar-LY-ImanNeural">')
                && str_contains($body, 'pitch="+6%"')
                && str_contains($body, '&lt;b&gt; &amp; شوف')
                && ! str_contains($body, 'https://x.test') && ! str_contains($body, '**');
        });
    }

    public function test_azure_rejects_non_audio_and_bad_voice_names_fall_back(): void
    {
        $this->enableAzure();
        config(['chatflex.speech.azure.voice' => '"><evil']);
        $this->assertSame('ar-LY-ImanNeural', app(AzureSpeech::class)->voice());
        config(['chatflex.speech.azure.region' => 'bad.host/']);
        $this->assertFalse(app(AzureSpeech::class)->available());
        $this->enableAzure();
        $user = User::factory()->create();
        $reply = $this->reply($user);
        Http::preventStrayRequests();
        Http::fake(['https://westeurope.tts.speech.microsoft.com/*' => Http::response('<html>nope</html>')]);
        $this->withToken($user->createToken('test')->plainTextToken);
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertStatus(503)->assertJsonPath('code', 'speech_failed');
    }

    public function test_greeting_is_rendered_once_and_reused(): void
    {
        Storage::fake('local');
        $this->enableAzure();
        $user = User::factory()->create();
        $wav = 'RIFF'.pack('V', 236).'WAVEfmt '.str_repeat("\0", 24).str_repeat("\0", 200);
        Http::preventStrayRequests();
        Http::fake(['https://westeurope.tts.speech.microsoft.com/*' => Http::response($wav)]);
        $this->getJson('/api/v1/voice/greeting')->assertUnauthorized();
        $this->withToken($user->createToken('test')->plainTextToken);
        $this->get('/api/v1/voice/greeting')->assertOk()->assertHeader('Content-Type', 'audio/wav');
        $this->get('/api/v1/voice/greeting')->assertOk();
        Http::assertSentCount(1);
        Http::assertSent(fn ($request) => str_contains($request->body(), 'شات فليكس'));
        $this->getJson('/api/v1/voice/config')->assertJsonPath('data.greeting', config('chatflex.speech.greeting'));
    }

    public function test_tone_guess_and_voice_mode_prompt(): void
    {
        $this->assertSame('happy', SpeechTone::guess('مبروك عليك الشغل الجديد'));
        $this->assertSame('sad', SpeechTone::guess('الله يرحمه ويصبركم'));
        $this->assertSame('warm', SpeechTone::guess('باهي، نقدر نعاونك'));
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $this->withToken($user->createToken('test')->plainTextToken)
            ->postJson('/api/v1/conversations/'.$conversation->id.'/messages', ['content' => 'أهلا', 'request_key' => (string) Str::uuid(), 'mode' => 'voice'])
            ->assertCreated();
        $this->withToken($user->createToken('test2')->plainTextToken)
            ->postJson('/api/v1/conversations/'.$conversation->id.'/messages', ['content' => 'أهلا', 'request_key' => (string) Str::uuid(), 'mode' => 'shout'])
            ->assertUnprocessable();
    }

    public function test_the_opening_sentence_plays_first_then_only_the_rest_is_read(): void
    {
        $this->enable();
        $user = User::factory()->create();
        $other = User::factory()->create();
        $reply = $this->reply($user, 'باهي، توّا نشوفلك. الطلب بيوصلك بعد شوية.');
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::response($this->audioResponse())]);
        $preview = '/api/v1/conversations/'.$reply->conversation_id.'/speech/preview';
        $this->withToken($other->createToken('test')->plainTextToken);
        $this->postJson($preview, ['consent_version' => 1, 'text' => 'باهي، توّا نشوفلك.'])->assertNotFound();
        $this->app['auth']->forgetGuards();
        $this->withToken($user->createToken('test')->plainTextToken);
        $this->postJson($preview, ['consent_version' => 1, 'text' => str_repeat('ا', 241)])->assertUnprocessable();
        $this->postJson($preview, ['consent_version' => 1, 'text' => 'باهي، توّا نشوفلك.'])->assertOk()->assertHeader('Content-Type', 'audio/wav');
        $this->assertSame(1, DB::table('speech_daily_attempts')->where('scope', 'preview')->value('attempts'));
        $this->postJson($this->url($reply), ['consent_version' => 1, 'after' => 'شي ثاني خالص.'])->assertStatus(409);
        $this->postJson($this->url($reply), ['consent_version' => 1, 'after' => 'باهي، توّا نشوفلك.'])->assertOk();
        $this->postJson($this->url($reply), ['consent_version' => 1, 'after' => 'باهي، توّا نشوفلك.'])->assertOk()->assertHeader('X-Chatflex-Speech-Replayed', 'true');
        Http::assertSentCount(2);
        Http::assertSent(fn ($request) => str_ends_with($request['contents'][0]['parts'][0]['text'], "## Transcript:\nباهي، توّا نشوفلك."));
        Http::assertSent(fn ($request) => str_ends_with($request['contents'][0]['parts'][0]['text'], "## Transcript:\nالطلب بيوصلك بعد شوية."));
    }

    public function test_the_voice_is_told_to_sound_libyan(): void
    {
        $this->enable();
        $user = User::factory()->create();
        $reply = $this->reply($user);
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::response($this->audioResponse())]);
        $this->withToken($user->createToken('test')->plainTextToken);
        $this->postJson($this->url($reply), ['consent_version' => 1])->assertOk();
        Http::assertSent(fn ($request) => str_contains($request['contents'][0]['parts'][0]['text'], 'ليبي أصلي')
            && str_contains($request['contents'][0]['parts'][0]['text'], 'ڨال'));
    }
}
