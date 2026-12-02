<?php

namespace Tests\Feature;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class OpenAiProviderTest extends TestCase
{
    public function test_optional_provider_sends_context_without_storing_at_provider(): void
    {
        config(['chatflex.ai_provider' => 'openai', 'chatflex.openai.api_key' => 'test-secret', 'chatflex.openai.model' => 'test-model']);
        Http::fake(['api.openai.com/v1/responses' => Http::response([
            'status' => 'completed', 'output' => [['type' => 'message', 'content' => [['type' => 'output_text', 'text' => 'أهلاً']]]],
        ])]);
        $result = app(AiProvider::class)->respond(new AiRequest(message: 'كيف حالك؟', context: ['messages' => [['role' => 'user', 'content' => 'مرحبًا']]]));
        $this->assertSame('أهلاً', $result->text);
        Http::assertSent(fn ($request) => $request->url() === 'https://api.openai.com/v1/responses'
            && $request->hasHeader('Authorization', 'Bearer test-secret')
            && $request['store'] === false && count($request['input']) === 2);
    }

    public function test_unknown_provider_is_not_silently_fallback_to_mock(): void
    {
        config(['chatflex.ai_provider' => 'unknown']);
        $this->expectException(\RuntimeException::class);
        app(AiProvider::class);
    }
}
