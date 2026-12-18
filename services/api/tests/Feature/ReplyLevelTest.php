<?php

namespace Tests\Feature;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class ReplyLevelTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_fast_is_short_and_a_free_customer_asking_for_smart_gets_auto(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'باهي']]],
            'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 4]])]);
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'سرعة', 'request_key' => 'ba64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن الجو؟', 'request_key' => '7c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15', 'level' => 'fast',
        ])->assertCreated()->assertJsonPath('meta.level', 'fast');
        Http::assertSent(fn ($request) => str_contains($request['messages'][0]['content'], 'اختار «سريع»'));

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'فسرلي الضرايب', 'request_key' => '8c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15', 'level' => 'smart',
        ])->assertCreated()->assertJsonPath('meta.level', 'auto');

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'سلام', 'request_key' => '9c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15', 'level' => 'genius',
        ])->assertUnprocessable();
    }

    public function test_smart_uses_the_stronger_deepseek_model_with_thinking(): void
    {
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'ds-test-key', 'chatflex.deepseek.model' => 'deepseek-flash']);
        Http::fake(['api.deepseek.com/*' => Http::response(['choices' => [['message' => ['content' => 'خطوة بخطوة']]],
            'usage' => ['prompt_tokens' => 12, 'completion_tokens' => 30]])]);

        $result = app(AiProvider::class)->respond(new AiRequest(message: 'احسبلي الربح', context: ['level' => 'smart']));

        $this->assertSame('deepseek-v4-pro', $result->model);
        Http::assertSent(fn ($request) => $request['model'] === 'deepseek-v4-pro'
            && $request['thinking'] === ['type' => 'enabled'] && $request['max_tokens'] === 8192);
    }
}
