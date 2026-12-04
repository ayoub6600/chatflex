<?php

namespace Tests\Feature;

use App\Http\Controllers\Api\V1\MessageFeedbackController;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Tests\TestCase;

class MessageFeedbackTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function exchange(User $user): array
    {
        $token = $user->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'سؤال', 'request_key' => 'ba64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');
        $messages = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'شن الجو اليوم؟', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2'])
            ->assertCreated()->json('data');

        return [$token, $id, $messages[0]['id'], $messages[1]['id']];
    }

    public function test_thumbs_down_asks_the_owner_and_can_be_taken_back(): void
    {
        [$token, $id, $question, $reply] = $this->exchange(User::factory()->create());
        $url = "/api/v1/conversations/{$id}/messages/{$reply}/feedback";

        $this->withToken($token)->postJson($url, ['rating' => 'down'])->assertOk()->assertJsonPath('data.rating', 'down');
        $this->assertDatabaseHas('ai_escalations', ['assistant_message_id' => $reply, 'user_message_id' => $question,
            'question' => 'شن الجو اليوم؟', 'reason' => MessageFeedbackController::REASON, 'status' => 'pending']);
        $this->withToken($token)->getJson("/api/v1/conversations/{$id}")->assertJsonPath('data.messages.1.rating', 'down')
            ->assertJsonPath('data.messages.0.rating', null);

        // Changing to 👍 withdraws the unanswered question.
        $this->withToken($token)->postJson($url, ['rating' => 'up'])->assertOk();
        $this->assertDatabaseCount('ai_escalations', 0);
        $this->assertDatabaseHas('message_feedback', ['message_id' => $reply, 'rating' => 1]);

        $this->withToken($token)->postJson($url, ['rating' => 'down'])->assertOk();
        $this->withToken($token)->postJson($url, ['rating' => 'down'])->assertOk();
        $this->assertDatabaseCount('ai_escalations', 1);

        $this->withToken($token)->postJson($url, ['rating' => 'none'])->assertOk();
        $this->assertDatabaseCount('message_feedback', 0);
        $this->assertDatabaseCount('ai_escalations', 0);
    }

    public function test_answered_questions_stay_and_others_cannot_rate(): void
    {
        $owner = User::factory()->create();
        [$token, $id, $question, $reply] = $this->exchange($owner);
        $url = "/api/v1/conversations/{$id}/messages/{$reply}/feedback";
        $this->withToken($token)->postJson($url, ['rating' => 'down'])->assertOk();
        \DB::table('ai_escalations')->update(['status' => 'answered', 'owner_answer' => 'الجو باهي']);
        $this->withToken($token)->postJson($url, ['rating' => 'up'])->assertOk();
        $this->assertDatabaseHas('ai_escalations', ['status' => 'answered']);

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$question}/feedback", ['rating' => 'up'])->assertNotFound();
        $this->withToken($token)->postJson($url, ['rating' => 'meh'])->assertUnprocessable();
        $stranger = User::factory()->create()->createToken('test')->plainTextToken;
        $this->app['auth']->forgetGuards();
        $this->withToken($stranger)->postJson($url, ['rating' => 'down'])->assertNotFound();
    }
}
