<?php

namespace Tests\Feature;

use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Tests\TestCase;

class OfflineSyncTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_a_reply_written_on_the_phone_is_saved_without_charging_and_replays(): void
    {
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $token = $user->createToken('test')->plainTextToken;
        $payload = ['content' => 'شن نطيب للعشاء؟', 'reply' => 'دير مكرونة مبكبكة، ساهلة وتشبع.', 'request_key' => '7b1f0a52-3c4d-4e6f-9a1b-2c3d4e5f6a7b', 'model' => 'qwen3.5-2b-q4'];
        $first = $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/offline-sync", $payload)
            ->assertCreated()->assertJsonPath('data.1.on_device', true)->assertJsonPath('data.1.role', 'assistant')->json('data');
        $replay = $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/offline-sync", $payload)
            ->assertOk()->assertJsonPath('meta.replayed', true)->json('data');
        $this->assertSame([$first[0]['id'], $first[1]['id']], [$replay[0]['id'], $replay[1]['id']]);
        $this->assertDatabaseCount('messages', 2);
        $this->assertDatabaseHas('conversation_requests', ['provider' => 'on_device', 'model_id' => 'qwen3.5-2b-q4', 'status' => 'completed']);
        $this->assertDatabaseCount('ai_daily_attempts', 0);
        $this->assertDatabaseCount('ledger_entries', 0);
        $this->withToken($token)->getJson("/api/v1/conversations/{$conversation->id}")
            ->assertOk()->assertJsonPath('data.messages.1.on_device', true)->assertJsonPath('data.messages.0.on_device', false);
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/offline-sync", array_merge($payload, ['reply' => 'غير']))->assertConflict();
    }

    public function test_someone_else_cannot_sync_into_my_chat(): void
    {
        $conversation = Conversation::factory()->create(['user_id' => User::factory()->create()->id]);
        $token = User::factory()->create()->createToken('test')->plainTextToken;
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/offline-sync", ['content' => 'x', 'reply' => 'y', 'request_key' => '7b1f0a52-3c4d-4e6f-9a1b-2c3d4e5f6a7c'])->assertNotFound();
        $this->assertDatabaseCount('messages', 0);
    }
}
