<?php

namespace Tests\Feature;

use App\Domains\Dictation\Dictation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class DictationTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function as(User $user): static
    {
        $this->app['auth']->forgetGuards();

        return $this->withToken($user->createToken('mobile')->plainTextToken);
    }

    private function owner(): User
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => true])->save();

        return $user;
    }

    /** Two seconds of 16 kHz mono speech. */
    private function phrase(): UploadedFile
    {
        $data = str_repeat("\x10\x00\xf0\xff", 16000);
        $wav = 'RIFF'.pack('V', 36 + strlen($data)).'WAVEfmt '.pack('VvvVVvv', 16, 1, 1, 16000, 32000, 2, 16).'data'.pack('V', strlen($data)).$data;

        return UploadedFile::fake()->createWithContent('phrase.wav', $wav);
    }

    public function test_without_an_engine_the_app_keeps_the_phone_recognizer(): void
    {
        config(['chatflex.dictation.groq_key' => '', 'chatflex.openai.api_key' => '', 'chatflex.search.enabled' => false]);
        $user = User::factory()->create();

        $this->as($user)->getJson('/api/v1/dictation')->assertOk()->assertJsonPath('data.engine', null);
        $this->as($user)->post('/api/v1/dictation/transcribe', ['audio' => $this->phrase()], ['Accept' => 'application/json'])
            ->assertStatus(503)->assertJsonPath('code', 'dictation_unavailable');
    }

    public function test_whisper_hears_a_phrase_with_libyan_hints_and_known_spellings_are_fixed(): void
    {
        config(['chatflex.dictation.groq_key' => 'gsk_test', 'chatflex.dictation.daily_seconds' => 60]);
        Http::fake(['api.groq.com/*' => Http::response(['text' => ' نبي نمشي مصراته انشاء الله '])]);
        $user = User::factory()->create();

        $this->as($user)->getJson('/api/v1/dictation')->assertOk()->assertJsonPath('data.engine', 'groq')
            ->assertJsonPath('data.seconds_left', 60);
        $this->as($user)->post('/api/v1/dictation/transcribe', ['audio' => $this->phrase(), 'before' => 'السلام عليكم'], ['Accept' => 'application/json'])
            ->assertOk()->assertJsonPath('data.text', 'نبي نمشي مصراتة إن شاء الله');

        Http::assertSent(function (ClientRequest $request) {
            $body = $request->body();

            return str_contains($request->url(), 'audio/transcriptions')
                && str_contains($body, 'whisper-large-v3')
                && str_contains($body, 'توّا')
                && str_contains($body, 'السلام عليكم');
        });
        // Two seconds were spent; an early look at a phrase is free.
        $this->as($user)->getJson('/api/v1/dictation')->assertJsonPath('data.seconds_left', 58);
        $this->as($user)->post('/api/v1/dictation/transcribe', ['audio' => $this->phrase(), 'partial' => '1'], ['Accept' => 'application/json'])->assertOk();
        $this->as($user)->getJson('/api/v1/dictation')->assertJsonPath('data.seconds_left', 58);
    }

    public function test_silence_that_whisper_turns_into_youtube_phrases_is_dropped(): void
    {
        config(['chatflex.dictation.groq_key' => 'gsk_test']);
        Http::fake(['api.groq.com/*' => Http::response(['text' => 'اشتركوا في القناة.'])]);

        $this->as(User::factory()->create())->post('/api/v1/dictation/transcribe', ['audio' => $this->phrase()], ['Accept' => 'application/json'])
            ->assertOk()->assertJsonPath('data.text', '');
    }

    public function test_a_finished_day_falls_back_to_the_phone(): void
    {
        config(['chatflex.dictation.groq_key' => 'gsk_test', 'chatflex.dictation.daily_seconds' => 1]);
        Http::fake(['api.groq.com/*' => Http::response(['text' => 'باهي'])]);
        $user = User::factory()->create();

        $this->as($user)->post('/api/v1/dictation/transcribe', ['audio' => $this->phrase()], ['Accept' => 'application/json'])->assertOk();
        $this->as($user)->getJson('/api/v1/dictation')->assertJsonPath('data.engine', null);
        $this->as($user)->post('/api/v1/dictation/transcribe', ['audio' => $this->phrase()], ['Accept' => 'application/json'])
            ->assertStatus(429)->assertJsonPath('code', 'dictation_limit');
    }

    public function test_the_final_pass_fixes_mishearings_keeps_the_dialect_and_marks_doubtful_words(): void
    {
        config(['chatflex.deepseek.api_key' => 'sk_test']);
        Http::fake(['api.deepseek.com/*' => Http::response(['choices' => [['message' => ['content' => json_encode([
            'text' => 'توّا نبّي نمشي لسوق الجمعة، شن رأيك؟', 'unsure' => ['الجمعة', 'كلمة مش موجودة'],
        ], JSON_UNESCAPED_UNICODE)]]]])]);

        $this->as(User::factory()->create())->postJson('/api/v1/dictation/polish', ['text' => 'توا نبي نمشي لسوق الجمعه شن رايك', 'phone' => 'توا نبي نمشي سوق الجمعة'])
            ->assertOk()
            ->assertJsonPath('data.text', 'توّا نبّي نمشي لسوق الجمعة، شن رأيك؟')
            ->assertJsonPath('data.unsure', ['الجمعة']);

        Http::assertSent(function (ClientRequest $request) {
            $messages = $request->data()['messages'] ?? [];

            return str_contains($messages[0]['content'] ?? '', 'ممنوع تحوّل الليبي لفصحى')
                && str_contains($messages[1]['content'] ?? '', 'سماع ثاني من التلفون');
        });
    }

    public function test_a_fix_that_answers_instead_of_fixing_is_thrown_away(): void
    {
        config(['chatflex.deepseek.api_key' => 'sk_test']);
        Http::fake(['api.deepseek.com/*' => Http::response(['choices' => [['message' => ['content' => json_encode([
            'text' => 'أهلاً! أكيد، هذي قائمة كاملة بأفضل المطاعم في طرابلس مع الأسعار والعناوين وأوقات الفتح.', 'unsure' => [],
        ], JSON_UNESCAPED_UNICODE)]]]])]);

        $this->as(User::factory()->create())->postJson('/api/v1/dictation/polish', ['text' => 'وين نلقى مطعم باهي'])
            ->assertOk()->assertJsonPath('data.text', 'وين نلقى مطعم باهي');
    }

    public function test_customers_fixes_wait_for_the_owner_who_switches_them_on(): void
    {
        $customer = User::factory()->create();
        $owner = $this->owner();
        $this->as($customer)->postJson('/api/v1/dictation/learn', ['heard' => 'قرقارش', 'written' => 'ڨرڨارش'])->assertOk();
        $this->as($customer)->postJson('/api/v1/dictation/learn', ['heard' => 'قرقارش', 'written' => 'ڨرڨارش'])->assertOk();

        $row = DB::table('dictation_words')->first();
        $this->assertFalse((bool) $row->active);
        $this->assertSame('customer', $row->source);
        $this->assertSame(2, (int) $row->times);
        $this->assertSame('نمشي قرقارش', app(Dictation::class)->applyWords('نمشي قرقارش'));

        $this->actingAs($customer, 'web')->getJson('/admin/api/dictation/words')->assertForbidden();
        $this->actingAs($owner, 'web')->getJson('/admin/api/dictation/words')->assertOk()->assertJsonPath('data.0.heard', 'قرقارش');
        $this->actingAs($owner, 'web')->putJson('/admin/api/dictation/words/'.$row->id, ['heard' => 'قرقارش', 'written' => 'ڨرڨارش', 'active' => true])->assertOk();
        $this->assertSame('نمشي ڨرڨارش', app(Dictation::class)->applyWords('نمشي قرقارش'));

        $id = $this->actingAs($owner, 'web')->postJson('/admin/api/dictation/words', ['heard' => '', 'written' => 'ChatFlex'])
            ->assertCreated()->json('data.id');
        $this->assertContains('ChatFlex', app(Dictation::class)->knownWords());
        $this->actingAs($owner, 'web')->deleteJson('/admin/api/dictation/words/'.$id)->assertOk();
        $this->assertNotContains('ChatFlex', app(Dictation::class)->knownWords());
    }
}
