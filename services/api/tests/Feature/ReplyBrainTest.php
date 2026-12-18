<?php

namespace Tests\Feature;

use App\Domains\Ai\ReplyBrain;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Tests\TestCase;

class ReplyBrainTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_hard_asks_are_told_apart_from_small_talk(): void
    {
        foreach (['سلام', 'شن حالك يا صاحبي؟', 'باهي تمام', 'هههه والله'] as $chat) {
            $this->assertFalse(ReplyBrain::isHard($chat), $chat);
        }
        foreach (['احسبلي قداش نربح لو بعت 30 قطعة بـ 12 دينار', 'ديرلي خطة لمحل قهوة في طرابلس', 'قارن بين ايفون 17 وسامسونج S26',
            'كم 1250 * 18؟', 'ليش السيارة تسخن في الصيف؟', 'اكتبلي رسالة رسمية للبلدية'] as $work) {
            $this->assertTrue(ReplyBrain::isHard($work), $work);
        }
        $this->assertTrue(ReplyBrain::isHard('شوف', hasAttachment: true));
        $this->assertTrue(ReplyBrain::isHard("نبي:\n1. نص إعلان\n2. سعر مقترح"));
    }

    public function test_fresh_facts_and_follow_up_search_queries(): void
    {
        $this->assertTrue(ReplyBrain::needsFreshFacts('شن آخر أخبار الدوري الليبي؟'));
        $this->assertTrue(ReplyBrain::needsFreshFacts('بكم سعر الذهب اليوم؟'));
        $this->assertFalse(ReplyBrain::needsFreshFacts('اكتبلي قصيدة على أمي'));
        $history = [['role' => 'user', 'content' => 'شن أحسن تلفون في 2026؟'], ['role' => 'assistant', 'content' => '...']];
        $this->assertSame("شن أحسن تلفون في 2026؟\nوبكم توا؟", ReplyBrain::searchQuery('وبكم توا؟', $history));
    }

    public function test_auto_thinks_on_hard_asks_with_the_strong_model_for_the_owner_only(): void
    {
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'ds-test-key', 'chatflex.deepseek.model' => 'deepseek-flash',
            'chatflex.free_tier_free_models_only' => false]);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'deepseek']);
        Http::fake(['api.deepseek.com/*' => Http::response(['choices' => [['message' => ['content' => 'تمام']]],
            'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 4]])]);
        $send = function (User $user, string $content, string $key): void {
            $this->app['auth']->forgetGuards();
            $token = $user->createToken('mobile')->plainTextToken;
            $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'ذكاء', 'request_key' => $key])->json('data.id');
            $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
                'content' => $content, 'request_key' => (string) Str::uuid(),
            ])->assertCreated();
        };

        $send(User::factory()->create(), 'سلام عليكم', 'ba64170a-8629-4d40-9294-6153cac0687f');
        Http::assertSent(fn ($request) => $request['thinking'] === ['type' => 'disabled'] && $request['model'] === 'deepseek-flash'
            && str_contains($request['messages'][0]['content'], 'نفّذ الطلب كامل'));

        $send(User::factory()->create(), 'احسبلي الربح لو بعت 30 قطعة بـ 12 دينار', 'ca64170a-8629-4d40-9294-6153cac0687f');
        Http::assertSent(fn ($request) => $request['thinking'] === ['type' => 'enabled'] && $request['model'] === 'deepseek-flash');

        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $send($owner, 'ديرلي خطة تسويق للمحل', 'da64170a-8629-4d40-9294-6153cac0687f');
        Http::assertSent(fn ($request) => $request['thinking'] === ['type' => 'enabled'] && $request['model'] === 'deepseek-v4-pro'
            && $request['max_tokens'] === 8192);
    }
}
