<?php

namespace Tests\Feature;

use App\Domains\Desktop\DesktopAgent;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class DesktopAgentTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
    }

    private function reply(string $text): array
    {
        return ['id' => 'x', 'model' => 'openrouter/free', 'choices' => [['message' => ['content' => $text], 'finish_reason' => 'stop']],
            'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 5]];
    }

    public function test_chat_request_becomes_a_job_the_computer_runs_and_reports_back(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('desktop')->plainTextToken;

        // The computer checks in: nothing to do yet, but now the chat knows it is there.
        $this->withToken($token)->postJson('/api/v1/desktop/hello', ['machine' => 'SHOP-PC', 'found' => [['name' => 'أبو غريس', 'path' => 'C:\\AbuGhris\\ag.exe']]])
            ->assertOk()->assertJsonPath('data.jobs', []);

        Http::fakeSequence('openrouter.ai/*')
            ->push($this->reply("تمام، بديت.\n[[PC اعمل فاتورة مبدئية للزبون محمد: 3 حليب نيدو | whatsapp:me]]"))
            ->push($this->reply('{"thought":"افتح الفاتورة","actions":[{"do":"focus","app":"أبو غريس"},{"do":"click","el":4},{"do":"rm -rf"}],"done":false}'))
            ->push($this->reply('```json {"actions":[],"done":true,"summary":"فاتورة مبدئية 152 لمحمد، الإجمالي 135 د.ل","capture":true} ```'));

        $conversation = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'x', 'request_key' => '4b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a10'])->json('data.id');
        $text = $this->withToken($token)->postJson("/api/v1/conversations/$conversation/messages", ['content' => 'اعملي فاتورة مبدئية لمحمد 3 حليب نيدو وابعثهالي واتساب', 'request_key' => '5b7f3a1e-1c2d-4e5f-9a8b-7c6d5e4f3a11'])
            ->assertCreated()->json('data.1.content');
        $this->assertStringNotContainsString('[[PC', $text);
        $this->assertStringContainsString('قاعد نخدم على الكمبيوتر', $text);

        $jobs = $this->withToken($token)->postJson('/api/v1/desktop/hello', ['machine' => 'SHOP-PC'])->assertOk()->json('data.jobs');
        $this->assertCount(1, $jobs);
        $this->assertSame('whatsapp:me', $jobs[0]['deliver']);
        $id = $jobs[0]['id'];
        // Picked up once only.
        $this->withToken($token)->postJson('/api/v1/desktop/hello', ['machine' => 'SHOP-PC'])->assertJsonPath('data.jobs', []);

        $step = $this->withToken($token)->postJson("/api/v1/desktop/jobs/$id/step", ['title' => 'أبو غريس', 'elements' => [['i' => 4, 'type' => 'Button', 'name' => 'فاتورة مبدئية']]])
            ->assertOk()->json('data');
        $this->assertFalse($step['done']);
        $this->assertSame(['focus', 'click'], array_column($step['actions'], 'do'));
        $done = $this->withToken($token)->postJson("/api/v1/desktop/jobs/$id/step", ['title' => 'فاتورة'])->assertOk()->json('data');
        $this->assertTrue($done['done']);
        $this->assertTrue($done['capture']);

        $this->withToken($token)->postJson("/api/v1/desktop/jobs/$id/finish", ['ok' => true, 'summary' => $done['summary'], 'sent' => 'انبعتت على واتسابك.'])->assertOk();
        $this->assertSame('done', DB::table('desktop_jobs')->where('id', $id)->value('status'));
        $last = DB::table('messages')->where('conversation_id', $conversation)->orderByDesc('id')->value('content');
        $this->assertStringContainsString('فاتورة مبدئية 152', $last);

        // «وقّف» stops a job that is running.
        $next = app(DesktopAgent::class)->queue($user, null, ['goal' => 'جرد', 'deliver' => 'chat']);
        $this->withToken($token)->postJson('/api/v1/desktop/hello', ['machine' => 'SHOP-PC'])->assertJsonPath('data.jobs.0.id', $next);
        $this->withToken($token)->postJson('/api/v1/desktop/jobs/cancel')->assertOk()->assertJsonPath('data.stopped', 1);
        $this->withToken($token)->postJson("/api/v1/desktop/jobs/$next/step", [])->assertNotFound();

        // Someone else can't touch the job.
        $other = User::factory()->create()->createToken('x')->plainTextToken;
        $this->withToken($other)->postJson("/api/v1/desktop/jobs/$id/step", [])->assertNotFound();
    }

    public function test_without_a_computer_online_the_chat_has_no_pc_instruction(): void
    {
        $user = User::factory()->create();
        $this->assertNull(app(DesktopAgent::class)->online($user));
        $this->assertNull(DesktopAgent::extract('مرحبا')['job']);
    }
}
