<?php

namespace Tests\Feature;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Providers\OpenRouterFreeProvider;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Str;
use Tests\TestCase;

class AiTrialLimitsTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_account_and_platform_limits_reserve_once_and_replays_work_after_exhaustion(): void
    {
        $this->freezeTime();
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['platform_daily_limit' => 2, 'account_daily_limit' => 1, 'free_model' => 'vendor/model:free', 'max_output_tokens' => 96]);
        Http::preventStrayRequests();
        Http::fake(['openrouter.ai/api/v1/chat/completions' => Http::response(['choices' => [['message' => ['content' => 'Answer']]]])]);
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $token = $user->createToken('test')->plainTextToken;
        $payload = ['content' => 'hello', 'request_key' => (string) Str::uuid()];
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", $payload)->assertCreated();
        $denied = ['content' => 'second', 'request_key' => (string) Str::uuid()];

        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", $denied)->assertTooManyRequests()
            ->assertJsonPath('code', 'account_daily_limit')->assertHeader('Retry-After');
        $this->assertSame(1, DB::table('ai_daily_attempts')->where('scope', 'platform')->value('attempts'));
        $this->assertDatabaseMissing('conversation_requests', ['request_key' => $denied['request_key']]);
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", $payload)->assertOk()->assertJsonPath('meta.replayed', true);
        $this->withToken($token)->getJson('/api/v1/usage')->assertOk()->assertJsonPath('data.daily_requests.used', 1)->assertJsonPath('data.daily_requests.limit', 1);
        Http::assertSent(fn ($request) => $request['model'] === 'vendor/model:free' && $request['max_tokens'] === 96 && $request['provider']['max_price']['prompt'] === 0);

        $other = User::factory()->create();
        $otherConversation = Conversation::factory()->create(['user_id' => $other->id]);
        Auth::forgetGuards();
        $this->withToken($other->createToken('test')->plainTextToken)
            ->postJson("/api/v1/conversations/{$otherConversation->id}/messages", ['content' => 'other', 'request_key' => (string) Str::uuid()])->assertCreated();
        $this->assertSame(2, DB::table('ai_daily_attempts')->where('scope', 'platform')->value('attempts'));
        $third = User::factory()->create();
        $thirdConversation = Conversation::factory()->create(['user_id' => $third->id]);
        Auth::forgetGuards();
        $this->withToken($third->createToken('test')->plainTextToken)
            ->postJson("/api/v1/conversations/{$thirdConversation->id}/messages", ['content' => 'third', 'request_key' => (string) Str::uuid()])
            ->assertTooManyRequests()->assertJsonPath('code', 'platform_daily_limit');
        Http::assertSentCount(2);
    }

    public function test_limits_reset_at_utc_midnight_and_a_previously_denied_key_can_be_retried(): void
    {
        $this->travelTo(now('UTC')->setDate(2026, 12, 2)->setTime(23, 59, 59));
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['account_daily_limit' => 1]);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'Answer']]]])]);
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $token = $user->createToken('test')->plainTextToken;
        $first = ['content' => 'hello', 'request_key' => (string) Str::uuid()];
        $second = ['content' => 'hello again', 'request_key' => (string) Str::uuid()];
        $url = "/api/v1/conversations/{$conversation->id}/messages";
        $this->withToken($token)->postJson($url, $first)->assertCreated();
        $this->withToken($token)->postJson($url, $second)->assertTooManyRequests()->assertHeader('Retry-After', '1');
        $this->travel(1)->seconds();

        $this->withToken($token)->postJson($url, $second)->assertCreated();

        $this->withToken($token)->getJson('/api/v1/usage')->assertOk()->assertJsonPath('data.daily_requests.used', 1)
            ->assertJsonPath('data.daily_requests.resets_at', '2026-12-04T00:00:00+00:00');
        Http::assertSentCount(2);
    }

    public function test_failed_live_calls_keep_their_admission_and_are_not_called_again(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['account_daily_limit' => 1]);
        Http::fake(['openrouter.ai/*' => Http::response([], 500)]);
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $token = $user->createToken('test')->plainTextToken;
        $payload = ['content' => 'hello', 'request_key' => (string) Str::uuid()];
        $url = "/api/v1/conversations/{$conversation->id}/messages";

        $this->withToken($token)->postJson($url, $payload)->assertStatus(503);
        $this->withToken($token)->postJson($url, $payload)->assertConflict()->assertJsonPath('status', 'failed');

        $this->assertSame(1, DB::table('ai_daily_attempts')->where('scope', 'account')->value('attempts'));
        // Three tries inside the first request (the free router picks another model each time), none after.
        Http::assertSentCount(3);
    }

    public function test_a_failing_free_model_is_tried_again_before_the_person_sees_an_error(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test']);
        Http::fake(['openrouter.ai/*' => Http::sequence()->push(['error' => ['message' => 'Provider returned error']], 502)
            ->push(['choices' => [['message' => ['content' => 'أهلا بيك']]]])]);
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);

        $this->withToken($user->createToken('test')->plainTextToken)
            ->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'هلا', 'request_key' => (string) Str::uuid()])
            ->assertCreated()->assertJsonPath('data.1.content', 'أهلا بيك');
        Http::assertSentCount(2);
    }

    public function test_mock_requests_do_not_consume_live_attempts(): void
    {
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $token = $user->createToken('test')->plainTextToken;

        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'hello', 'request_key' => (string) Str::uuid()])->assertCreated();

        $this->assertDatabaseCount('ai_daily_attempts', 0);
        $this->withToken($token)->getJson('/api/v1/usage')->assertOk()->assertJsonPath('data.daily_requests.applies', false);
    }

    public function test_switching_off_a_previously_resolved_live_provider_returns_409_without_contacting_it(): void
    {
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        Http::preventStrayRequests();
        Http::fake();
        $this->app->instance(AiProvider::class, new OpenRouterFreeProvider);

        $this->withToken($user->createToken('test')->plainTextToken)
            ->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'hello', 'request_key' => (string) Str::uuid()])
            ->assertConflict()->assertJsonPath('code', 'ai_settings_changed')->assertJsonMissingPath('retry_at');

        $this->assertDatabaseCount('conversation_requests', 0);
        Http::assertNothingSent();
    }

    public function test_missing_settings_storage_denies_new_requests_and_returns_unknown_daily_usage(): void
    {
        $user = User::factory()->create();
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        Schema::drop('ai_runtime_settings');
        $token = $user->createToken('test')->plainTextToken;

        $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'hello', 'request_key' => (string) Str::uuid()])
            ->assertStatus(503)->assertJsonPath('code', 'ai_configuration_unavailable');

        $this->assertDatabaseCount('conversation_requests', 0);
        $this->withToken($token)->getJson('/api/v1/usage')->assertOk()
            ->assertJsonPath('data.daily_requests.available', false)->assertJsonPath('data.daily_requests.used', null);
    }
}
