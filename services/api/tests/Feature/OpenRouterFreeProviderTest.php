<?php

namespace Tests\Feature;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class OpenRouterFreeProviderTest extends TestCase
{
    public function test_uses_free_router_and_zero_price_cap_with_bounded_output(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test-secret', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        Http::fake(['openrouter.ai/api/v1/chat/completions' => Http::response(['choices' => [['message' => ['content' => 'أهلًا']]]])]);
        $result = app(AiProvider::class)->respond(new AiRequest(message: 'مرحبا', context: ['messages' => [['role' => 'user', 'content' => 'سابق']]]));
        $this->assertSame('أهلًا', $result->text);
        Http::assertSent(fn ($request) => $request->url() === 'https://openrouter.ai/api/v1/chat/completions'
            && $request['model'] === 'openrouter/free'
            && $request['provider']['max_price'] === ['prompt' => 0, 'completion' => 0, 'request' => 0]
            && $request['max_tokens'] === 512 && count($request['messages']) === 2);
    }

    public function test_rejects_paid_model_even_when_configured_by_mistake(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test', 'chatflex.openrouter_free.model' => 'some/paid-model']);
        Http::fake();
        try {
            app(AiProvider::class)->respond(new AiRequest(message: 'hello'));
            $this->fail('Paid model was not rejected.');
        } catch (\RuntimeException) {
            Http::assertNothingSent();
        }
    }
}
