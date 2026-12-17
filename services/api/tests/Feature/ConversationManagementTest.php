<?php

namespace Tests\Feature;

use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Tests\TestCase;

class ConversationManagementTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_customers_pin_rename_and_delete_their_chats(): void
    {
        $user = User::factory()->create();
        $old = Conversation::factory()->create(['user_id' => $user->id, 'title' => 'قديمة']);
        $old->forceFill(['updated_at' => now()->subDay()])->saveQuietly();
        $new = Conversation::factory()->create(['user_id' => $user->id, 'title' => 'جديدة']);
        $token = $user->createToken('test')->plainTextToken;

        $this->withToken($token)->getJson('/api/v1/conversations')->assertJsonPath('data.0.id', $new->id)->assertJsonPath('data.0.pinned', false);

        $this->withToken($token)->patchJson("/api/v1/conversations/{$old->id}", ['pinned' => true, 'title' => '  مثبتة  '])
            ->assertOk()->assertJsonPath('data.pinned', true)->assertJsonPath('data.title', 'مثبتة');
        $this->withToken($token)->getJson('/api/v1/conversations')->assertJsonPath('data.0.id', $old->id)->assertJsonPath('data.0.pinned', true);
        $this->assertTrue($old->fresh()->updated_at->lt(now()->subHours(23)));

        $this->withToken($token)->patchJson("/api/v1/conversations/{$old->id}", ['pinned' => false])->assertJsonPath('data.pinned', false);
        $this->withToken($token)->patchJson("/api/v1/conversations/{$old->id}", ['title' => str_repeat('ا', 121)])->assertUnprocessable();

        $this->withToken($token)->deleteJson("/api/v1/conversations/{$new->id}")->assertNoContent();
        $this->withToken($token)->getJson('/api/v1/conversations')->assertJsonCount(1, 'data');
        $this->withToken($token)->getJson("/api/v1/conversations/{$new->id}")->assertNotFound();
        $this->withToken($token)->postJson("/api/v1/conversations/{$new->id}/messages", ['content' => 'سلام', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2'])->assertNotFound();
        $this->assertDatabaseHas('conversations', ['id' => $new->id]);
    }

    public function test_customers_file_chats_in_folders(): void
    {
        $user = User::factory()->create();
        $chat = Conversation::factory()->create(['user_id' => $user->id, 'title' => 'واجب']);
        $token = $user->createToken('test')->plainTextToken;

        $this->withToken($token)->getJson('/api/v1/conversations')->assertJsonPath('data.0.folder', null);
        $this->withToken($token)->patchJson("/api/v1/conversations/{$chat->id}", ['folder' => '  الدراسة   والجامعة '])
            ->assertOk()->assertJsonPath('data.folder', 'الدراسة والجامعة');
        $this->withToken($token)->getJson('/api/v1/conversations')->assertJsonPath('data.0.folder', 'الدراسة والجامعة');
        $this->withToken($token)->patchJson("/api/v1/conversations/{$chat->id}", ['folder' => str_repeat('ا', 41)])->assertUnprocessable();
        $this->withToken($token)->patchJson("/api/v1/conversations/{$chat->id}", ['folder' => ''])->assertJsonPath('data.folder', null);
        $this->withToken($token)->patchJson("/api/v1/conversations/{$chat->id}", ['folder' => 'شغل'])->assertJsonPath('data.folder', 'شغل');
        $this->withToken($token)->patchJson("/api/v1/conversations/{$chat->id}", ['folder' => null])->assertJsonPath('data.folder', null);
    }

    public function test_others_cannot_touch_a_chat(): void
    {
        $conversation = Conversation::factory()->create();
        $token = User::factory()->create()->createToken('test')->plainTextToken;
        $this->withToken($token)->patchJson("/api/v1/conversations/{$conversation->id}", ['pinned' => true])->assertNotFound();
        $this->withToken($token)->deleteJson("/api/v1/conversations/{$conversation->id}")->assertNotFound();
    }
}
