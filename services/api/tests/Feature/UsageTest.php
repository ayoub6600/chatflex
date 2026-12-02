<?php

namespace Tests\Feature;

use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class UsageTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_usage_is_owned_and_does_not_count_a_replayed_response_twice(): void
    {
        $this->travelTo(now('UTC')->setDate(2026, 12, 2)->setTime(12, 0));
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test']);
        Http::fake(['openrouter.ai/*' => Http::response([
            'choices' => [['message' => ['content' => 'رد']]],
            'usage' => ['prompt_tokens' => 12, 'completion_tokens' => 8],
        ])]);
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $token = $user->createToken('test')->plainTextToken;
        $data = ['content' => 'مرحبا', 'request_key' => '1f83dba1-a23e-4a26-85c4-dd13de9bc4cb'];
        $this->getJson('/api/v1/usage')->assertUnauthorized();
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", $data)->assertCreated();
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", $data)->assertOk();
        $this->withToken($token)->getJson('/api/v1/usage')->assertOk()
            ->assertJsonPath('data.completed_replies', 1)->assertJsonPath('data.measured_replies', 1)
            ->assertJsonPath('data.input_tokens', 12)->assertJsonPath('data.output_tokens', 8)
            ->assertJsonPath('data.plan_limit', null);
        $other = User::factory()->create()->createToken('other')->plainTextToken;
        Auth::forgetGuards();
        $this->withToken($other)->getJson('/api/v1/usage')->assertOk()->assertJsonPath('data.completed_replies', 0)->assertJsonPath('data.input_tokens', null);
        $this->travel(8)->days();
        Auth::forgetGuards();
        $this->withToken($token)->getJson('/api/v1/usage')->assertOk()->assertJsonPath('data.completed_replies', 0);
    }
}
