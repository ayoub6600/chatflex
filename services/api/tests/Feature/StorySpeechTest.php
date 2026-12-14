<?php

namespace Tests\Feature;

use App\Domains\Ai\Personas;
use App\Domains\Ai\Speech\GeminiSpeech;
use App\Http\Controllers\Api\V1\SpeechController;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class StorySpeechTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_storyteller_is_a_known_persona(): void
    {
        $this->assertContains('storyteller', Personas::NAMES);
        $this->assertStringContainsString('قصص أطفال', Personas::instruction('storyteller'));
    }

    public function test_long_stories_split_at_sentence_ends_under_the_part_limit(): void
    {
        $sentence = str_repeat('كلمة ', 20).'خلصت.';
        $parts = SpeechController::storyParts(str_repeat($sentence.' ', 12));
        $this->assertGreaterThan(1, count($parts));
        foreach ($parts as $part) {
            $this->assertLessThanOrEqual(SpeechController::STORY_PART_CHARACTERS, mb_strlen($part));
            $this->assertStringEndsWith('خلصت.', $part);
        }
        $this->assertSame(['قصة قصيرة.'], SpeechController::storyParts('قصة قصيرة.'));
        foreach (SpeechController::storyParts(str_repeat('بلا نقطة ', 200)) as $part) {
            $this->assertLessThanOrEqual(SpeechController::STORY_PART_CHARACTERS, mb_strlen($part));
        }
    }

    public function test_parts_are_read_in_the_story_voice_cached_and_limited(): void
    {
        config(['chatflex.speech.provider' => 'gemini', 'chatflex.speech.gemini.free_project_confirmed' => true, 'chatflex.speech.gemini.key' => 'k',
            'chatflex.speech.account_daily_limit' => 2]);
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $text = "سارة والنجمة\n".str_repeat('كانت سارة تحب تتفرج على النجوم من سطح الحوش كل ليلة. ', 14);
        $story = $conversation->messages()->create(['role' => 'assistant', 'content' => $text]);
        Http::preventStrayRequests();
        Http::fake([GeminiSpeech::ENDPOINT => Http::response(['candidates' => [['content' => ['parts' => [['inlineData' => ['mimeType' => 'audio/L16;codec=pcm;rate=24000', 'data' => base64_encode(str_repeat("\0\0", 4800))]]]]]]])]);
        $url = fn (int $part) => "/api/v1/conversations/{$conversation->id}/messages/{$story->id}/story/{$part}";
        $this->postJson($url(0), ['consent_version' => 1])->assertUnauthorized();
        $this->withToken($user->createToken('t')->plainTextToken);
        $this->postJson($url(0), [])->assertUnprocessable();
        $first = $this->postJson($url(0), ['consent_version' => 1])->assertOk()->assertHeader('Content-Type', 'audio/wav')
            ->assertHeader('X-Chatflex-Speech-Replayed', 'false');
        $count = (int) $first->headers->get('X-Chatflex-Story-Parts');
        $this->assertGreaterThan(1, $count);
        Http::assertSent(fn ($request) => str_contains(json_encode($request->data(), JSON_UNESCAPED_UNICODE), 'جدة حنونة')
            && str_contains(json_encode($request->data(), JSON_UNESCAPED_UNICODE), 'سارة والنجمة.'));
        $this->postJson($url(0), ['consent_version' => 1])->assertOk()->assertHeader('X-Chatflex-Speech-Replayed', 'true');
        $this->postJson($url(1), ['consent_version' => 1])->assertOk();
        $this->postJson($url($count), ['consent_version' => 1])->assertNotFound();
        if ($count > 2) {
            $this->postJson($url(2), ['consent_version' => 1])->assertStatus(429);
        }
        $this->assertSame(2, DB::table('speech_daily_attempts')->where('scope', 'account')->value('attempts'));
        $this->postJson("/api/v1/conversations/{$conversation->id}/messages/{$story->id}/story/0", ['consent_version' => 1, 'text' => 'x'])->assertUnprocessable();
    }
}
