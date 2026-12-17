<?php

namespace Tests\Feature;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class FastRepliesTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function conversation(User $user, string $token): int
    {
        return $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'سريع', 'request_key' => 'ba64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');
    }

    public function test_reply_streams_piece_by_piece_then_the_saved_result(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('test')->plainTextToken;
        $id = $this->conversation($user, $token);
        $response = $this->withToken($token)->post("/api/v1/conversations/{$id}/messages/stream", ['content' => 'مرحبا يا صاحبي', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2'], ['Accept' => 'text/event-stream']);
        $response->assertOk();
        $body = $response->streamedContent();
        $this->assertStringContainsString("event: delta\n", $body);
        $this->assertStringContainsString("event: done\n", $body);
        preg_match('/event: done\ndata: (.+)\n/', $body, $done);
        $result = json_decode($done[1], true);
        $this->assertSame(201, $result['status']);
        $this->assertSame('assistant', $result['body']['data'][1]['role']);
        $this->assertDatabaseCount('messages', 2);
    }

    public function test_stream_reports_validation_problems_in_the_done_event(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('test')->plainTextToken;
        $id = $this->conversation($user, $token);
        $body = $this->withToken($token)->post("/api/v1/conversations/{$id}/messages/stream", ['content' => 'x'], ['Accept' => 'text/event-stream'])->streamedContent();
        $this->assertStringContainsString('"status":422', $body);
    }

    public function test_assistant_reacts_to_the_customers_message(): void
    {
        $this->app->bind(AiProvider::class, fn () => new class implements AiProvider
        {
            public function id(): string
            {
                return 'mock';
            }

            public function models(): array
            {
                return [];
            }

            public function respond(AiRequest $request): AiResult
            {
                return new AiResult(text: '[[REACT:❤]] العفو يا غالي!', model: 'test', usage: ['billable' => false]);
            }
        });
        $user = User::factory()->create();
        $token = $user->createToken('test')->plainTextToken;
        $id = $this->conversation($user, $token);
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'يعطيك الصحة', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2'])
            ->assertCreated()->assertJsonPath('data.0.reaction', '❤️')->assertJsonPath('data.1.content', 'العفو يا غالي!');
        $this->withToken($token)->getJson("/api/v1/conversations/{$id}")->assertJsonPath('data.messages.0.reaction', '❤️');
    }

    public function test_app_errors_with_context_are_kept(): void
    {
        $payload = ['kind' => 'network', 'code' => 'timeout', 'message' => 'x', 'platform' => 'android'];
        $this->postJson('/api/v1/app-errors', ['context' => ['screen' => 'chat', 'retry' => 2]] + $payload)->assertStatus(202);
        $this->postJson('/api/v1/app-errors', ['context' => ['bad' => ['nested']]] + $payload)->assertStatus(422);
    }

    public function test_app_errors_are_grouped_and_the_owner_can_note_a_fix(): void
    {
        $payload = ['kind' => 'network', 'code' => 'timeout', 'message' => 'Timed out after 30 s', 'platform' => 'ios', 'app_version' => '1.0.0+11'];
        $this->postJson('/api/v1/app-errors', $payload)->assertStatus(202);
        $this->postJson('/api/v1/app-errors', ['message' => 'Timed out after 45 s'] + $payload)->assertStatus(202);
        $this->assertSame(1, DB::table('app_errors')->count());
        $this->assertSame(2, (int) DB::table('app_errors')->value('count'));

        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->actingAs($owner, 'web');
        $list = $this->getJson('/admin/api/console/errors')->assertOk()->assertJsonPath('data.0.count', 2);
        $errorId = $list->json('data.0.id');
        $this->putJson("/admin/api/console/errors/{$errorId}", ['status' => 'resolved', 'note' => 'النت ضعيف عند الزبون'])->assertOk();
        $this->assertDatabaseHas('app_errors', ['id' => $errorId, 'status' => 'resolved']);
    }

    public function test_customer_sees_and_signs_out_other_devices(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('iPhone')->plainTextToken;
        $user->createToken('Mac');
        $user->createToken('Windows');
        $this->withToken($token)->getJson('/api/v1/auth/sessions')->assertOk()->assertJsonCount(3, 'data');
        $this->withToken($token)->postJson('/api/v1/auth/sessions/others')->assertOk();
        $this->assertSame(1, $user->tokens()->count());
    }
}
