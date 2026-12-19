<?php

namespace Tests\Feature;

use App\Domains\Ai\Streaming\ReplyStream;
use App\Http\Controllers\Api\V1\ConversationController;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Tests\TestCase;

class DeepThinkingTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function deepseek(): void
    {
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'ds-test-key', 'chatflex.deepseek.model' => 'deepseek-flash',
            'chatflex.free_tier_free_models_only' => false]);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'deepseek']);
        Http::fake(['api.deepseek.com/*' => Http::response(['choices' => [['message' => [
            'content' => "| الخطة | السعر |\n|---|---|\n| أ | 10 |", 'reasoning_content' => 'نبدا نقسم المسألة لخطوات.',
        ]]], 'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 40]])]);
    }

    /** @return array{0: string, 1: int} */
    private function chat(User $user): array
    {
        $this->app['auth']->forgetGuards();
        $token = $user->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'عميق', 'request_key' => (string) Str::uuid()])->json('data.id');

        return [$token, $id];
    }

    public function test_deep_thinking_thinks_long_and_keeps_its_steps_with_the_reply(): void
    {
        $this->deepseek();
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        [$token, $id] = $this->chat($owner);

        $response = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'سلام', 'request_key' => (string) Str::uuid(), 'deep' => true,
        ])->assertCreated()->assertJsonPath('meta.deep', 'on')
            ->assertJsonPath('data.1.thinking', 'نبدا نقسم المسألة لخطوات.');
        $this->assertGreaterThanOrEqual(1, $response->json('data.1.thinking_seconds'));
        Http::assertSent(fn ($request) => $request['thinking'] === ['type' => 'enabled'] && $request['model'] === 'deepseek-v4-pro'
            && $request['max_tokens'] === 12288 && str_contains(json_encode($request['messages'], JSON_UNESCAPED_UNICODE), 'تفكير عميق')
            && str_contains($request['messages'][0]['content'], '```chart'));

        // Opening the chat later shows the same thinking, folded above the reply.
        $this->withToken($token)->getJson("/api/v1/conversations/{$id}")
            ->assertJsonPath('data.messages.1.thinking', 'نبدا نقسم المسألة لخطوات.');
    }

    public function test_small_talk_without_deep_keeps_no_thinking(): void
    {
        $this->deepseek();
        [$token, $id] = $this->chat(User::factory()->create());
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'سلام', 'request_key' => (string) Str::uuid(),
        ])->assertCreated()->assertJsonPath('data.1.thinking', null)->assertJsonPath('meta.deep', null);
    }

    public function test_free_accounts_get_a_few_deep_thoughts_a_day(): void
    {
        $this->deepseek();
        DB::table('ai_runtime_settings')->where('id', 1)->update(['account_daily_limit' => 50]);
        [$token, $id] = $this->chat(User::factory()->create());
        for ($i = 0; $i < ConversationController::FREE_DEEP_PER_DAY; $i++) {
            $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
                'content' => 'سلام '.$i, 'request_key' => (string) Str::uuid(), 'deep' => true,
            ])->assertCreated()->assertJsonPath('meta.deep', 'on');
        }
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'سلام مرة ثانية', 'request_key' => (string) Str::uuid(), 'deep' => true,
        ])->assertCreated()->assertJsonPath('meta.deep', 'limit')->assertJsonPath('data.1.thinking', null);
    }

    public function test_thoughts_reach_the_app_in_a_few_pieces_and_stop_once_the_answer_starts(): void
    {
        $events = [];
        $stream = new ReplyStream;
        $stream->open(function (array $piece) use (&$events) {
            $events[] = $piece;
        });
        foreach (['نفكر ', 'في ', 'الطلب'] as $piece) {
            $stream->thought($piece);
        }
        $stream->delta('الجواب');
        $stream->thought('متأخر');

        $thoughts = array_values(array_filter($events, fn ($e) => isset($e['thought'])));
        $this->assertSame('نفكر في الطلب', implode('', array_column($thoughts, 'thought')));
        $this->assertLessThanOrEqual(2, count($thoughts));
        $this->assertSame(['delta' => 'الجواب'], end($events));
    }
}
