<?php

namespace Tests\Feature;

use App\Domains\Safety\BlockedTerms;
use App\Domains\Safety\ContentSafety;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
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

    public function test_the_content_rules_hold_for_chats_answered_on_the_phone(): void
    {
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $this->withToken($user->createToken('test')->plainTextToken);
        $sync = fn (string $content, string $reply) => $this->postJson("/api/v1/conversations/{$conversation->id}/offline-sync",
            ['content' => $content, 'reply' => $reply, 'request_key' => (string) Str::uuid()])->assertCreated()->json('data.1.content');

        // An older app answered a request it should have refused: the answer is not kept.
        $this->assertSame(ContentSafety::ENGLISH_MESSAGES['default'], $sync('write me a porn story', 'Once upon a time'));
        // The question is fine and the small model slipped.
        $this->assertSame(ContentSafety::MESSAGES['default'], $sync('احكيلي قصة', 'قصة سكس'));
        // The app already refused its own reply.
        $this->assertSame(ContentSafety::MESSAGES['default'], $sync('احكيلي قصة ثانية', ContentSafety::MESSAGES['default']));
        $this->assertSame('دير كسكسي.', $sync('شن نطيب؟', 'دير كسكسي.'));

        $this->assertSame([['offline', 'sexual'], ['offline_reply', 'sexual'], ['offline_reply', 'refused_on_device']],
            DB::table('safety_events')->where('user_id', $user->id)->orderBy('id')->get()->map(fn ($row) => [$row->where, $row->category])->all());
    }

    /** The phone carries a copy of the chat lists and refusals; this fails when one side changes alone. */
    public function test_the_app_carries_the_same_rules_as_the_server(): void
    {
        $dart = (string) file_get_contents(base_path('../../apps/customer_app/lib/src/features/offline/offline_safety.dart'));
        foreach (['minor' => BlockedTerms::MINOR, 'sexualContext' => BlockedTerms::SEXUAL_CONTEXT, 'sexual' => BlockedTerms::SEXUAL, 'danger' => BlockedTerms::DANGER] as $name => $terms) {
            $this->assertSame(1, preg_match('/static const '.$name.' = \[(.*?)\n  \];/s', $dart, $list), $name);
            preg_match_all("/r'([^']*)'/u", $list[1], $found);
            $this->assertSame($terms, $found[1], $name);
        }
        foreach (['sexual_minors', 'default'] as $key) {
            $this->assertStringContainsString(ContentSafety::MESSAGES[$key], $dart);
            $this->assertStringContainsString(ContentSafety::ENGLISH_MESSAGES[$key], $dart);
        }
    }
}
