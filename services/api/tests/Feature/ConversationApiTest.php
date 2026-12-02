<?php

namespace Tests\Feature;

use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Tests\TestCase;

class ConversationApiTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_messages_are_saved_and_return_a_mock_response(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'محادثتي'])->assertCreated()->json('data.id');
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'مرحبًا'])
            ->assertCreated()->assertJsonPath('meta.live', false)->assertJsonPath('data.1.role', 'assistant');
        $this->withToken($token)->getJson("/api/v1/conversations/{$id}")->assertOk()->assertJsonCount(2, 'data.messages')->assertJsonPath('data.messages.0.content', 'مرحبًا');
        $this->assertDatabaseCount('messages', 2);
    }

    public function test_guests_and_other_users_cannot_access_conversations(): void
    {
        $owner = User::factory()->create();
        $other = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $owner->id]);
        $this->getJson('/api/v1/conversations')->assertUnauthorized();
        $token = $other->createToken('test')->plainTextToken;
        $this->withToken($token)->getJson('/api/v1/conversations')->assertOk()->assertJsonCount(0, 'data');
        $this->withToken($token)->getJson("/api/v1/conversations/{$conversation->id}")->assertNotFound();
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'hello'])->assertNotFound();
    }

    public function test_search_finds_owned_titles_and_messages_without_exposing_other_users(): void
    {
        $owner = User::factory()->create();
        $other = User::factory()->create();
        $titleMatch = Conversation::factory()->create(['user_id' => $owner->id, 'title' => 'مبيعات الشركة']);
        $messageMatch = Conversation::factory()->create(['user_id' => $owner->id, 'title' => 'سؤال سابق']);
        $messageMatch->messages()->create(['role' => 'user', 'content' => 'كم مبيعات الأمس؟']);
        $otherConversation = Conversation::factory()->create(['user_id' => $other->id, 'title' => 'مبيعات سرية']);
        $otherConversation->messages()->create(['role' => 'user', 'content' => 'مبيعات سرية']);

        $this->getJson('/api/v1/conversations?q=مبيعات')->assertUnauthorized();
        $token = $owner->createToken('test')->plainTextToken;
        $ids = $this->withToken($token)->getJson('/api/v1/conversations?q='.urlencode('مبيعات'))
            ->assertOk()->assertJsonCount(2, 'data')->json('data.*.id');
        $this->assertEqualsCanonicalizing([$titleMatch->id, $messageMatch->id], $ids);
        $this->withToken($token)->getJson('/api/v1/conversations?q=%25')->assertOk()->assertJsonCount(0, 'data');
        $this->withToken($token)->getJson('/api/v1/conversations?q='.str_repeat('a', 121))->assertUnprocessable();
    }
}
