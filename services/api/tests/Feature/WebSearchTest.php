<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class WebSearchTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const GEMINI = 'generativelanguage.googleapis.com/*';

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free',
            'chatflex.speech.gemini.key' => 'gemini-key', 'chatflex.search.enabled' => true, 'chatflex.live.paid_key' => false,
            'chatflex.live.allow_emails' => '']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
    }

    private function chat(User $user): array
    {
        $token = $user->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'بحث', 'request_key' => 'ca64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');

        return [$token, $id];
    }

    public function test_the_owner_searches_the_web_and_the_reply_keeps_our_voice_with_sources(): void
    {
        Http::fake([
            self::GEMINI => Http::response(['candidates' => [[
                'content' => ['parts' => [['text' => '- سعر الدولار في السوق الموازي 7.9 دينار']]],
                'groundingMetadata' => ['webSearchQueries' => ['سعر الدولار ليبيا'],
                    'groundingChunks' => [['web' => ['uri' => 'https://vertexaisearch.cloud.google.com/x', 'title' => 'libyaobserver.ly']]]],
            ]]]),
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'الدولار توا حوالي ثمنية دينار 👌']]]]),
        ]);
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        [$token, $id] = $this->chat($owner);

        $response = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'قداش الدولار توا؟', 'request_key' => 'dc6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15', 'search' => true,
        ])->assertCreated()->assertJsonPath('meta.search', 'done');

        $reply = $response->json('data.1.content');
        $this->assertStringStartsWith('الدولار توا حوالي ثمنية دينار', $reply);
        $this->assertStringContainsString('[libyaobserver.ly](https://vertexaisearch.cloud.google.com/x)', $reply);
        $this->assertStringContainsString('https://www.google.com/search?q=', $reply);
        Http::assertSent(fn (ClientRequest $request) => str_contains($request->url(), 'gemini-3.8-flash:generateContent')
            && $request->hasHeader('x-goog-api-key', 'gemini-key') && isset($request['tools'][0]['google_search']));
        Http::assertSent(fn (ClientRequest $request) => str_contains($request->url(), 'openrouter.ai')
            && str_contains(implode("\n", array_column(array_filter($request['messages'], fn ($m) => $m['role'] === 'system'), 'content')), '7.9 دينار'));
    }

    public function test_a_customer_on_the_free_key_is_not_searched_for(): void
    {
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'باهي']]]])]);
        [$token, $id] = $this->chat(User::factory()->create());

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'أخبار اليوم', 'request_key' => 'ec6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15', 'search' => true,
        ])->assertCreated()->assertJsonPath('meta.search', 'unavailable');
        Http::assertNotSent(fn (ClientRequest $request) => str_contains($request->url(), 'generativelanguage'));
    }
}
