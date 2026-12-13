<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class LiboFeedbackReviewTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function owner(): User
    {
        $user = User::factory()->create(['name' => 'Owner']);
        $user->forceFill(['is_admin' => true])->save();

        return $user;
    }

    /** @return array{0: string, 1: int, 2: int} token, conversation, assistant reply */
    private function exchange(): array
    {
        $token = User::factory()->create(['name' => 'سالم'])->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'سؤال', 'request_key' => 'ba64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');
        $messages = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'شن الجو عندكم؟ رقمي 0912345678', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2'])
            ->assertCreated()->json('data');

        return [$token, $id, $messages[1]['id']];
    }

    public function test_customer_note_reaches_the_owner_and_a_change_resets_review(): void
    {
        [$token, $id, $reply] = $this->exchange();
        $url = "/api/v1/conversations/{$id}/messages/{$reply}/feedback";
        $this->withToken($token)->postJson($url, ['rating' => 'down', 'comment' => '  قصدي كيف حالك مش الطقس  '])->assertOk();
        $this->assertDatabaseHas('message_feedback', ['message_id' => $reply, 'comment' => 'قصدي كيف حالك مش الطقس', 'review_status' => 'pending']);
        $this->assertStringContainsString('قصدي كيف حالك', DB::table('ai_escalations')->value('reason'));

        DB::table('message_feedback')->update(['review_status' => 'approved', 'ideal_reply' => 'الجو تمام الحمد لله']);
        // Same rating and note again keeps the review; a new note sends it back.
        $this->withToken($token)->postJson($url, ['rating' => 'down', 'comment' => 'قصدي كيف حالك مش الطقس'])->assertOk();
        $this->assertDatabaseHas('message_feedback', ['review_status' => 'approved']);
        $this->withToken($token)->postJson($url, ['rating' => 'up'])->assertOk();
        $this->assertDatabaseHas('message_feedback', ['review_status' => 'pending', 'ideal_reply' => null, 'comment' => null]);
        $this->withToken($token)->postJson($url, ['rating' => 'down', 'comment' => str_repeat('x', 1001)])->assertUnprocessable();
    }

    public function test_owner_reviews_and_downloads_only_approved_scrubbed_examples(): void
    {
        [$token, $id, $reply] = $this->exchange();
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply}/feedback", ['rating' => 'down', 'comment' => 'غلط'])->assertOk();
        $feedback = (int) DB::table('message_feedback')->value('id');
        $this->flushHeaders();
        $this->app['auth']->forgetGuards();

        $this->getJson('/admin/api/teaching/feedback')->assertUnauthorized();
        $owner = $this->owner();
        $this->actingAs($owner, 'web')->getJson('/admin/api/teaching/feedback')->assertOk()
            ->assertJsonPath('meta.pending', 1)->assertJsonPath('data.0.rating', 'down')
            ->assertJsonPath('data.0.question', 'شن الجو عندكم؟ رقمي 0912345678')->assertJsonPath('data.0.comment', 'غلط');

        // Nothing exported before review.
        $this->assertSame('', $this->actingAs($owner, 'web')->get('/admin/api/teaching/feedback/export')->assertOk()->streamedContent());

        // A 👎 needs the right reply before it can be approved.
        $this->actingAs($owner, 'web')->postJson("/admin/api/teaching/feedback/{$feedback}/review", ['decision' => 'approve'])->assertUnprocessable();
        $this->actingAs($owner, 'web')->postJson("/admin/api/teaching/feedback/{$feedback}/review", ['decision' => 'approve', 'ideal_reply' => 'الجو تمام الحمد لله، وأنت كيفك يا سالم؟'])
            ->assertOk()->assertJsonPath('data.status', 'approved');
        $this->assertDatabaseHas('admin_audit_events', ['event' => 'libo.feedback.reviewed']);
        $this->actingAs($owner, 'web')->getJson('/admin/api/teaching/feedback?status=approved')->assertJsonPath('meta.approved', 1)
            ->assertJsonPath('data.0.ideal_reply', 'الجو تمام الحمد لله، وأنت كيفك يا سالم؟');

        $sft = $this->actingAs($owner, 'web')->get('/admin/api/teaching/feedback/export?kind=sft')->assertOk()->streamedContent();
        $row = json_decode(trim($sft), true);
        $this->assertSame('thumbs_down_fixed', $row['source']);
        $this->assertSame('شن الجو عندكم؟ رقمي [رقم_هاتف]', $row['messages'][1]['content']);
        $this->assertSame('الجو تمام الحمد لله، وأنت كيفك يا [اسم]؟', $row['messages'][2]['content']);
        $pref = json_decode(trim($this->actingAs($owner, 'web')->get('/admin/api/teaching/feedback/export?kind=preference')->assertOk()->streamedContent()), true);
        $this->assertNotSame($pref['chosen'], $pref['rejected']);

        $this->actingAs($owner, 'web')->postJson("/admin/api/teaching/feedback/{$feedback}/review", ['decision' => 'reject'])->assertOk();
        $this->assertSame('', $this->actingAs($owner, 'web')->get('/admin/api/teaching/feedback/export')->streamedContent());
        $this->actingAs($owner, 'web')->postJson('/admin/api/teaching/feedback/999/review', ['decision' => 'reject'])->assertNotFound();
    }
}
