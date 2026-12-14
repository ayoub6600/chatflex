<?php

namespace Tests\Feature;

use App\Domains\Teaching\UnmetRequests;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class UnmetRequestsTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_the_note_is_pulled_out_of_the_reply(): void
    {
        $found = UnmetRequests::extract("سامحني، الحجز ما نقدرش نديره توا.\n[[CANT: حجز طيران | ما عنديش ربط مع شركات الطيران]]");
        $this->assertSame('سامحني، الحجز ما نقدرش نديره توا.', $found['text']);
        $this->assertSame('حجز طيران', $found['category']);
        $this->assertSame('ما عنديش ربط مع شركات الطيران', $found['need']);

        $plain = UnmetRequests::extract('أهلا! كيف نعاونك؟');
        $this->assertNull($plain['category']);
        $this->assertSame('أهلا! كيف نعاونك؟', $plain['text']);
    }

    public function test_a_request_it_cannot_do_is_logged_and_the_note_hidden(): void
    {
        [$token, $conversationId, $user] = $this->customerConversation();

        $response = $this->withToken($token)->postJson("/api/v1/conversations/{$conversationId}/messages", [
            'content' => 'احجزلي تذكرة لإسطنبول!!', 'request_key' => '4d6d8f1e-6a51-4c55-9a51-4f1d2c3b4a10',
        ])->assertCreated();

        $this->assertStringNotContainsString('[[CANT', $response->json('data.1.content'));
        $this->assertDatabaseHas('unmet_requests', ['user_id' => $user->id, 'conversation_id' => $conversationId,
            'request' => 'احجزلي تذكرة لإسطنبول!!', 'category' => 'طلب تجريبي', 'need' => 'ما عنديش الأداة', 'status' => 'open']);
        $this->assertDatabaseCount('ai_escalations', 0);
    }

    public function test_owner_sees_requests_grouped_by_kind(): void
    {
        [$token, $conversationId] = $this->customerConversation();
        foreach (['a', 'b'] as $index => $suffix) {
            $this->withToken($token)->postJson("/api/v1/conversations/{$conversationId}/messages", [
                'content' => "طلب {$suffix}!!", 'request_key' => "5d6d8f1e-6a51-4c55-9a51-4f1d2c3b4a1{$index}",
            ])->assertCreated();
        }

        $this->actingAs($this->owner(), 'web');
        $this->getJson('/admin/api/console/unmet')->assertOk()
            ->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.category', 'طلب تجريبي')
            ->assertJsonPath('data.0.count', 2)
            ->assertJsonPath('data.0.customers', 1)
            ->assertJsonPath('data.0.examples.0.request', 'طلب b!!')
            ->assertJsonPath('summary.open', 2)
            ->assertJsonPath('summary.kinds', 1);
        $this->getJson('/admin/api/console/overview')->assertOk()->assertJsonPath('data.teaching.unmet_open', 2);
    }

    public function test_owner_teaches_the_way_and_customers_get_a_new_answer(): void
    {
        [$token, $conversationId, $user] = $this->customerConversation();
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversationId}/messages", [
            'content' => 'سوّيلي حاجة!!', 'request_key' => '6d6d8f1e-6a51-4c55-9a51-4f1d2c3b4a10',
        ])->assertCreated();
        $key = DB::table('unmet_requests')->value('category_key');

        $this->actingAs($this->owner(), 'web');
        $this->postJson('/admin/api/console/unmet/solve', ['key' => $key, 'how' => 'وجّهه لصفحة الحجز في تطبيقنا وعطيه الرابط.'])
            ->assertOk()->assertJsonPath('data.solved', 1)->assertJsonPath('data.retrying', 1);

        $this->assertDatabaseHas('dialect_lessons', ['source' => 'knowledge', 'active' => true,
            'guidance' => 'لما زبون يطلب «طلب تجريبي»: وجّهه لصفحة الحجز في تطبيقنا وعطيه الرابط.']);
        $row = DB::table('unmet_requests')->first();
        $this->assertSame('solved', $row->status);
        $this->assertSame('sent', $row->retry_status);
        $answer = DB::table('messages')->where('id', $row->retry_message_id)->first();
        $this->assertSame($conversationId, (int) $answer->conversation_id);
        $this->assertSame('assistant', $answer->role);
        $this->assertStringNotContainsString('[[', $answer->content);

        $this->getJson('/admin/api/console/unmet?status=solved')->assertOk()->assertJsonPath('data.0.examples.0.retry_status', 'sent');

        // The same request now gets a real answer, and nothing new is logged.
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversationId}/messages", [
            'content' => 'سوّيلي حاجة ثانية!!', 'request_key' => '7d6d8f1e-6a51-4c55-9a51-4f1d2c3b4a10',
        ])->assertCreated();
        $this->assertDatabaseCount('unmet_requests', 1);
        $this->assertSame(1, DB::table('admin_audit_events')->where('event', 'unmet.solved')->count());
        $this->assertNotNull($user);
    }

    public function test_owner_can_dismiss_and_reopen_a_kind(): void
    {
        [$token, $conversationId] = $this->customerConversation();
        $this->withToken($token)->postJson("/api/v1/conversations/{$conversationId}/messages", [
            'content' => 'حاجة!!', 'request_key' => '8d6d8f1e-6a51-4c55-9a51-4f1d2c3b4a10',
        ])->assertCreated();
        $key = DB::table('unmet_requests')->value('category_key');

        $this->actingAs($this->owner(), 'web');
        $this->postJson('/admin/api/console/unmet/dismiss', ['key' => $key])->assertOk()->assertJsonPath('data.dismissed', 1);
        $this->getJson('/admin/api/console/unmet')->assertOk()->assertJsonCount(0, 'data');
        $this->postJson('/admin/api/console/unmet/solve', ['key' => $key, 'how' => 'كذا وكذا'])->assertNotFound();
        $this->postJson('/admin/api/console/unmet/reopen', ['key' => $key])->assertOk();
        $this->getJson('/admin/api/console/unmet')->assertOk()->assertJsonCount(1, 'data');
    }

    public function test_only_the_owner_can_see_the_log(): void
    {
        $this->getJson('/admin/api/console/unmet')->assertUnauthorized();
        $this->actingAs(User::factory()->create(), 'web');
        $this->getJson('/admin/api/console/unmet')->assertForbidden();
        $this->postJson('/admin/api/console/unmet/solve', ['key' => 'x', 'how' => 'كذا وكذا'])->assertForbidden();
    }

    /** @return array{0: string, 1: int, 2: User} */
    private function customerConversation(): array
    {
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $conversationId = (int) $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'تجربة', 'request_key' => 'aa64170a-8629-4d40-9294-6153cac0687f'])
            ->assertCreated()->json('data.id');

        return [$token, $conversationId, $user];
    }

    private function owner(): User
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => true])->save();

        return $user;
    }
}
