<?php

namespace Tests\Feature;

use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class ConversationApiTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_messages_are_saved_and_return_a_mock_response(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'محادثتي', 'request_key' => 'ba64170a-8629-4d40-9294-6153cac0687f'])->assertCreated()->json('data.id');
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'مرحبًا', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2'])
            ->assertCreated()->assertJsonPath('meta.live', false)->assertJsonPath('data.1.role', 'assistant');
        $this->withToken($token)->getJson("/api/v1/conversations/{$id}")->assertOk()->assertJsonCount(2, 'data.messages')->assertJsonPath('data.messages.0.content', 'مرحبًا');
        $this->assertDatabaseCount('messages', 2);
    }

    public function test_retries_replay_same_operation_and_reject_different_content(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('test')->plainTextToken;
        $creation = ['title' => 'مبيعات', 'request_key' => '16a19ca7-08b3-4906-bb57-8123de39cacb'];
        $id = $this->withToken($token)->postJson('/api/v1/conversations', $creation)->assertCreated()->json('data.id');
        $this->withToken($token)->postJson('/api/v1/conversations', $creation)->assertOk()->assertJsonPath('data.id', $id);
        $this->withToken($token)->postJson('/api/v1/conversations', array_merge($creation, ['title' => 'آخر']))->assertConflict();
        $payload = ['content' => 'كم المبيعات؟', 'request_key' => 'e5471547-e357-4009-a9fa-bc826d55bcfa'];
        $first = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", $payload)->assertCreated()->json('data');
        $replay = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", $payload)->assertOk()->assertJsonPath('meta.replayed', true)->json('data');
        $this->assertEquals($first, $replay);
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", array_merge($payload, ['request_key' => strtoupper($payload['request_key'])]))->assertOk()->assertJsonPath('meta.replayed', true);
        $this->assertDatabaseCount('messages', 2);
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", array_merge($payload, ['content' => 'تغيير']))->assertConflict();
        $this->assertDatabaseCount('conversation_requests', 1);
    }

    public function test_in_flight_request_does_not_run_again(): void
    {
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $key = 'f5c4a1f5-89e1-4ffc-ae70-6e2e12e37420';
        \DB::table('conversation_requests')->insert([
            'conversation_id' => $conversation->id, 'request_key' => $key,
            'content_hash' => hash('sha256', 'مرحبا'), 'status' => 'pending',
            'created_at' => now(), 'updated_at' => now(),
        ]);
        $token = $user->createToken('test')->plainTextToken;
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'مرحبا', 'request_key' => $key])->assertConflict()->assertJsonPath('status', 'pending');
        $this->assertDatabaseCount('messages', 0);
    }

    public function test_provider_failure_does_not_cause_an_automatic_second_provider_call(): void
    {
        config(['chatflex.ai_provider' => 'openai', 'chatflex.openai.api_key' => 'test', 'chatflex.openai.model' => 'test']);
        Http::fake(['api.openai.com/v1/responses' => Http::response([], 500)]);
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $token = $user->createToken('test')->plainTextToken;
        $payload = ['content' => 'مرحبا', 'request_key' => 'eb30a411-077e-4017-9997-67d30cad2b9a'];
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", $payload)->assertStatus(503);
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", $payload)->assertConflict()->assertJsonPath('status', 'failed');
        Http::assertSentCount(1);
        $this->assertDatabaseCount('messages', 0);
    }

    public function test_completed_provider_request_is_not_called_twice_on_retry(): void
    {
        config(['chatflex.ai_provider' => 'openai', 'chatflex.openai.api_key' => 'test', 'chatflex.openai.model' => 'test']);
        Http::fake(['api.openai.com/v1/responses' => Http::response([
            'status' => 'completed', 'output' => [['type' => 'message', 'content' => [['type' => 'output_text', 'text' => 'جواب']]]],
        ])]);
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $token = $user->createToken('test')->plainTextToken;
        $payload = ['content' => 'مرحبا', 'request_key' => 'ec30a411-077e-4017-9997-67d30cad2b9a'];
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", $payload)->assertCreated()->assertJsonPath('meta.live', true);
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", $payload)->assertOk()->assertJsonPath('meta.replayed', true);
        Http::assertSentCount(1);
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
