<?php

namespace Tests\Feature;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class DeepSeekProviderTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_sends_system_history_and_bounded_output_with_thinking_off(): void
    {
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'ds-test-key', 'chatflex.deepseek.model' => 'deepseek-flash']);
        Http::fake(['api.deepseek.com/*' => Http::response(['choices' => [['message' => ['content' => 'أهلين']]],
            'usage' => ['prompt_tokens' => 12, 'completion_tokens' => 3]])]);

        $result = app(AiProvider::class)->respond(new AiRequest(message: 'شن الجو؟', context: [
            'system' => 'تكلم بالليبي', 'messages' => [['role' => 'user', 'content' => 'سابق']],
        ]));

        $this->assertSame('أهلين', $result->text);
        $this->assertSame(['input_tokens' => 12, 'output_tokens' => 3], $result->usage);
        Http::assertSent(fn ($request) => $request->url() === 'https://api.deepseek.com/chat/completions'
            && $request->hasHeader('Authorization', 'Bearer ds-test-key')
            && $request['model'] === 'deepseek-flash' && $request['max_tokens'] === 1536
            && $request['thinking'] === ['type' => 'disabled']
            && $request['messages'][0] === ['role' => 'system', 'content' => 'تكلم بالليبي'] && count($request['messages']) === 3);
    }

    public function test_unknown_model_or_missing_key_sends_nothing(): void
    {
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'k', 'chatflex.deepseek.model' => 'some-other-model']);
        Http::fake();
        $this->expectFailure(fn () => app(AiProvider::class)->respond(new AiRequest(message: 'hi')));
        config(['chatflex.deepseek.model' => 'deepseek-flash', 'chatflex.deepseek.api_key' => null]);
        $this->expectFailure(fn () => app(AiProvider::class)->respond(new AiRequest(message: 'hi')));
        Http::assertNothingSent();
    }

    public function test_falls_back_to_the_next_provider_when_deepseek_fails_but_never_to_mock(): void
    {
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'k', 'chatflex.ai_fallbacks' => 'mock, openrouter_free',
            'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        Http::fake(['api.deepseek.com/*' => Http::response(['error' => 'busy'], 503),
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'من الاحتياطي']]]])]);

        $provider = app(AiProvider::class);
        $result = $provider->respond(new AiRequest(message: 'هلا'));

        $this->assertSame('deepseek', $provider->id());
        $this->assertSame('من الاحتياطي', $result->text);
        $this->assertSame('openrouter_free', $result->usage['served_by']);
        Http::assertSentCount(2);
    }

    public function test_admin_can_activate_deepseek_only_with_a_server_key_and_permission(): void
    {
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->actingAs($owner, 'web');
        $payload = ['revision' => 1, 'provider' => 'deepseek', 'free_model' => 'openrouter/free',
            'max_output_tokens' => 512, 'platform_daily_limit' => 40, 'account_daily_limit' => 5];

        config(['chatflex.allow_admin_live_activation' => true, 'chatflex.deepseek.api_key' => null]);
        $this->getJson('/admin/api/ai-settings')->assertOk()->assertJsonPath('data.deepseek_key_configured', false);
        $this->putJson('/admin/api/ai-settings', $payload)->assertUnprocessable()->assertJsonValidationErrors('provider');

        config(['chatflex.deepseek.api_key' => 'ds-secret-value']);
        $this->putJson('/admin/api/ai-settings', $payload)->assertOk()->assertJsonPath('data.provider', 'deepseek')
            ->assertJsonPath('data.deepseek_key_configured', true)->assertDontSee('ds-secret-value');
        $this->assertStringNotContainsString('ds-secret-value', (string) DB::table('admin_audit_events')->value('details'));
    }

    private function expectFailure(callable $call): void
    {
        try {
            $call();
            $this->fail('Expected the provider to refuse.');
        } catch (\RuntimeException) {
            $this->addToAssertionCount(1);
        }
    }
}
