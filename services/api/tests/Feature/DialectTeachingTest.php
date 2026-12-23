<?php

namespace Tests\Feature;

use App\Domains\Teaching\DialectTeacher;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class DialectTeachingTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_only_an_admin_session_can_use_teaching_endpoints(): void
    {
        $user = User::factory()->create();
        $this->getJson('/admin/api/teaching/escalations')->assertUnauthorized();
        $this->withToken($user->createToken('mobile')->plainTextToken)->getJson('/admin/api/teaching/lessons')->assertUnauthorized();
        $this->actingAs($user, 'web')->postJson('/admin/api/teaching/lessons', ['phrase' => 'شن الجو', 'guidance' => 'تحية'])->assertForbidden();
        $this->assertDatabaseCount('dialect_lessons', 0);
    }

    public function test_unclear_customer_message_is_escalated_with_a_holding_reply(): void
    {
        [$token, $conversationId] = $this->customerConversation();

        $this->withToken($token)->postJson("/api/v1/conversations/{$conversationId}/messages", [
            'content' => 'نبي نطرّش الطلبية؟؟', 'request_key' => '0b6d8f1e-6a51-4c55-9a51-4f1d2c3b4a10',
        ])->assertCreated()->assertJsonPath('data.1.content', DialectTeacher::HOLDING_REPLY);

        $this->assertDatabaseHas('ai_escalations', ['conversation_id' => $conversationId, 'question' => 'نبي نطرّش الطلبية؟؟', 'status' => 'pending']);
        $this->assertStringNotContainsString(DialectTeacher::ESCALATE_MARKER, DB::table('messages')->where('role', 'assistant')->value('content'));
        $this->actingAs($this->owner(), 'web')->getJson('/admin/api/teaching/escalations')->assertOk()
            ->assertJsonPath('meta.pending', 1)->assertJsonPath('data.0.question', 'نبي نطرّش الطلبية؟؟')
            ->assertJsonMissingPath('data.0.user_id');
    }

    public function test_owner_answer_replies_to_the_customer_and_becomes_a_lesson_used_next_time(): void
    {
        [$token, $conversationId] = $this->customerConversation();
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversationId}/messages", [
            'content' => 'نبي نطرّش الطلبية؟؟', 'request_key' => '1c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a11',
        ])->assertCreated();
        $escalationId = DB::table('ai_escalations')->value('id');

        $this->actingAs($this->owner(), 'web')->postJson("/admin/api/teaching/escalations/{$escalationId}/answer", [
            'phrase' => 'نطرّش الطلبية', 'answer' => '«نطرّش» يعني نبعث أو نرسل. اسأله وين يبي يوصل الطلب.',
            'reply_to_customer' => true, 'customer_reply' => 'تقصد تبي تبعث الطلبية؟ قولي العنوان ونكملوا.',
        ])->assertOk()->assertJsonPath('data.source', 'escalation')->assertJsonPath('data.phrase', 'نطرّش الطلبية');

        $this->assertDatabaseHas('ai_escalations', ['id' => $escalationId, 'status' => 'answered']);
        Auth::forgetGuards();
        $this->withToken($token)->getJson("/api/v1/conversations/{$conversationId}")->assertOk()
            ->assertJsonCount(3, 'data.messages')->assertJsonPath('data.messages.2.content', 'تقصد تبي تبعث الطلبية؟ قولي العنوان ونكملوا.');

        $this->withToken($token)->postJson("/api/v1/conversations/{$conversationId}/messages", [
            'content' => 'نبي نطرش الطلبية لبنغازي', 'request_key' => '2c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a12',
        ])->assertCreated()->assertJsonPath('data.1.content', 'رد تجريبي محلي يستعمل درس المالك: «نطرّش» يعني نبعث أو نرسل. اسأله وين يبي يوصل الطلب.');
        $this->assertSame(1, DB::table('ai_escalations')->count());

        $this->actingAs(User::where('is_admin', true)->first(), 'web')
            ->postJson("/admin/api/teaching/escalations/{$escalationId}/answer", ['answer' => 'مرة ثانية', 'reply_to_customer' => false])
            ->assertConflict()->assertJsonPath('code', 'escalation_closed');
        $this->assertSame(1, DB::table('admin_audit_events')->where('event', 'teaching.escalation.answered')->count());
    }

    public function test_owner_can_answer_without_messaging_the_customer_or_dismiss(): void
    {
        [$token, $conversationId] = $this->customerConversation();
        foreach (['3c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a13', '4c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a14'] as $index => $key) {
            $this->withToken($token)->postJson("/api/v1/conversations/{$conversationId}/messages", ['content' => "سؤال {$index}؟؟", 'request_key' => $key])->assertCreated();
        }
        [$first, $second] = DB::table('ai_escalations')->orderBy('id')->pluck('id')->all();
        $this->actingAs($this->owner(), 'web');

        $this->postJson("/admin/api/teaching/escalations/{$first}/answer", ['answer' => 'شرح', 'reply_to_customer' => true])
            ->assertUnprocessable()->assertJsonValidationErrors('customer_reply');
        $this->postJson("/admin/api/teaching/escalations/{$first}/answer", ['answer' => 'شرح للموديل', 'reply_to_customer' => false])->assertOk();
        $this->postJson("/admin/api/teaching/escalations/{$second}/dismiss")->assertOk()->assertJsonPath('data.status', 'dismissed');
        $this->postJson("/admin/api/teaching/escalations/{$second}/dismiss")->assertConflict();
        $this->postJson('/admin/api/teaching/escalations/999/dismiss')->assertNotFound();

        $this->assertSame(4, DB::table('messages')->where('conversation_id', $conversationId)->count());
        $this->getJson('/admin/api/teaching/escalations')->assertOk()->assertJsonPath('meta.pending', 0)->assertJsonCount(0, 'data');
        $this->getJson('/admin/api/teaching/escalations?status=answered')->assertOk()->assertJsonPath('data.0.owner_answer', 'شرح للموديل');
    }

    public function test_owner_manages_lessons_and_exports_only_active_ones(): void
    {
        $this->actingAs($this->owner(), 'web');
        $id = $this->postJson('/admin/api/teaching/lessons', ['phrase' => 'باهي', 'guidance' => 'تعني تمام أو موافق.'])
            ->assertCreated()->assertJsonPath('data.active', true)->assertJsonPath('data.source', 'owner')->json('data.id');
        $this->postJson('/admin/api/teaching/lessons', ['phrase' => 'هلبا', 'guidance' => 'تعني كثير.'])->assertCreated();
        $this->postJson('/admin/api/teaching/lessons', ['phrase' => '', 'guidance' => 'x'])->assertUnprocessable();

        $this->putJson("/admin/api/teaching/lessons/{$id}", ['phrase' => 'باهي', 'guidance' => 'تمام.', 'active' => false])
            ->assertOk()->assertJsonPath('data.active', false);
        $this->putJson('/admin/api/teaching/lessons/999', ['phrase' => 'x1', 'guidance' => 'y1'])->assertNotFound();
        $this->getJson('/admin/api/teaching/lessons?'.http_build_query(['q' => 'هلبا']))->assertOk()->assertJsonCount(1, 'data');

        $this->getJson('/admin/api/teaching/export')->assertOk()->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.messages.0.content', 'هلبا')->assertJsonPath('data.0.messages.1.content', 'تعني كثير.');
    }

    public function test_lessons_reach_a_live_provider_as_system_instructions_with_normalized_matching(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        DB::table('dialect_lessons')->insert(['phrase' => 'هلبا', 'guidance' => 'تعني كثير.', 'active' => true, 'source' => 'owner', 'created_at' => now(), 'updated_at' => now()]);
        DB::table('dialect_lessons')->insert(['phrase' => 'كلمة متوقفة', 'guidance' => 'سر', 'active' => false, 'source' => 'owner', 'created_at' => now(), 'updated_at' => now()]);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => DialectTeacher::ESCALATE_MARKER.' ما فهمتش «نطرّش»']]],
            'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 4]])]);
        [$token, $conversationId] = $this->customerConversation();

        $this->withToken($token)->postJson("/api/v1/conversations/{$conversationId}/messages", [
            'content' => 'عندي هَلْبا كلمة ونبي نطرّش', 'request_key' => '5c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15',
        ])->assertCreated()->assertJsonPath('data.1.content', DialectTeacher::HOLDING_REPLY);

        Http::assertSent(fn ($request) => $request['messages'][0]['role'] === 'system'
            && str_contains(implode("\n", array_column(array_filter($request['messages'], fn ($m) => $m['role'] === 'system'), 'content')), '«هلبا»: تعني كثير.')
            && ! str_contains(implode("\n", array_column(array_filter($request['messages'], fn ($m) => $m['role'] === 'system'), 'content')), 'سر'));
        $this->assertDatabaseHas('ai_escalations', ['reason' => 'ما فهمتش «نطرّش»']);
    }

    /** @return array{0: string, 1: int} */
    private function customerConversation(): array
    {
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'طلبية', 'request_key' => 'aa64170a-8629-4d40-9294-6153cac0687f'])
            ->assertCreated()->json('data.id');

        return [$token, $id];
    }

    private function owner(): User
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => true])->save();

        return $user;
    }
}
