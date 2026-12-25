<?php

namespace Tests\Feature;

use App\Domains\Agent\AgentTasks;
use App\Domains\Agent\WebPage;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class AgentTasksTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free',
            'chatflex.agent_tasks.max_load_per_core' => 1000]);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        WebPage::$resolver = fn (string $host) => $host === 'inside.example.ly' ? ['10.0.0.5'] : ['93.184.216.34'];
    }

    protected function tearDown(): void
    {
        WebPage::$resolver = null;
        parent::tearDown();
    }

    private function reply(string $text): array
    {
        return ['id' => 'x', 'model' => 'openrouter/free', 'choices' => [['message' => ['content' => $text], 'finish_reason' => 'stop']],
            'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 5]];
    }

    private function chat(string $token, string $content, ?string $model): array
    {
        $conversation = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'x', 'request_key' => fake()->uuid()])->json('data.id');
        if ($model !== null) {
            Http::fake(['openrouter.ai/*' => Http::response($this->reply($model))]);
        }
        $text = $this->withToken($token)->postJson("/api/v1/conversations/$conversation/messages", ['content' => $content, 'request_key' => fake()->uuid()])
            ->assertCreated()->json('data.1.content');

        return [$conversation, $text];
    }

    public function test_chat_hands_a_long_job_to_the_server_which_searches_reads_and_reports_with_a_push(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('t')->plainTextToken;
        Http::fake([
            'openrouter.ai/*' => Http::sequence()
                ->push($this->reply("تمام، بديت ندوّر.\n[[TASK قارن سعر ايفون 16 برو 256 في محلات طرابلس]]"))
                ->push($this->reply('{"do":"search","query":"سعر ايفون 16 برو طرابلس"}'))
                ->push($this->reply('{"do":"open","url":"https://shop.example.ly/iphone16"}'))
                ->push($this->reply('```json {"do":"done","note":"محل النور: 5200 د.ل","report":"| المحل | السعر |\n|---|---|\n| النور | 5200 د.ل |"} ```')),
            'html.duckduckgo.com/*' => Http::response('<html><body><a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fshop.example.ly%2Fiphone16">ايفون 16 - محل النور</a></body></html>', 200, ['Content-Type' => 'text/html']),
            'shop.example.ly/*' => Http::response('<html><head><title>النور</title></head><body><h1>iPhone 16 Pro</h1><p>السعر 5200 دينار</p><script>evil()</script></body></html>', 200, ['Content-Type' => 'text/html; charset=utf-8']),
        ]);
        [$conversation, $text] = $this->chat($token, 'قارنلي سعر ايفون 16 في محلات طرابلس', null);
        $this->assertStringNotContainsString('[[TASK', $text);
        $this->assertStringContainsString('مهامي', $text);

        $tasks = $this->withToken($token)->getJson('/api/v1/tasks')->assertOk()->json('data');
        $this->assertCount(1, $tasks);
        $this->assertSame('queued', $tasks[0]['status']);
        $this->assertSame($conversation, $tasks[0]['conversation_id']);

        $this->artisan('tasks:run', ['--seconds' => 5])->assertSuccessful();

        $task = DB::table('agent_tasks')->first();
        $this->assertSame('done', $task->status);
        $this->assertSame(3, (int) $task->steps);
        $result = DB::table('messages')->find($task->result_message_id);
        $this->assertSame($conversation, (int) $result->conversation_id);
        $this->assertStringContainsString('خلصت المهمة', $result->content);
        $this->assertStringContainsString('5200', $result->content);
        // The model saw the page's text without its scripts, and the search result's real address.
        $sentToModel = fn ($r) => str_contains($r->url(), 'openrouter') ? json_encode($r->data(), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES) : '';
        Http::assertSent(fn ($r) => str_contains($sentToModel($r), 'https://shop.example.ly/iphone16') && str_contains($sentToModel($r), 'السعر 5200'));
        Http::assertNotSent(fn ($r) => str_contains($sentToModel($r), 'evil()'));
    }

    public function test_a_form_that_sends_details_waits_for_the_customers_yes_and_payment_is_never_done(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('t')->plainTextToken;
        $started = app(AgentTasks::class)->start($user, 'احجزلي طاولة لشخصين في مطعم البحر الساعة 8');
        $form = '<html><body><form method="post" action="/book"><input name="name" placeholder="الاسم"><input name="people"><input type="hidden" name="_token" value="abc"><button>احجز</button></form></body></html>';
        Http::fake([
            'openrouter.ai/*' => Http::sequence()
                ->push($this->reply('{"do":"open","url":"https://restaurant.example.ly/"}'))
                ->push($this->reply('{"do":"fill","form":1,"fields":{"name":"أيوب","people":"2","evil":"x"},"why":"الحجز"}'))
                ->push($this->reply('{"do":"done","report":"تم الحجز رقم 77"}')),
            'restaurant.example.ly/book' => Http::response('<html><body>تم الحجز رقم 77</body></html>', 200, ['Content-Type' => 'text/html']),
            'restaurant.example.ly/*' => Http::response($form, 200, ['Content-Type' => 'text/html']),
        ]);
        $this->artisan('tasks:run', ['--seconds' => 5])->assertSuccessful();
        $task = DB::table('agent_tasks')->find($started['id']);
        $this->assertSame('waiting', $task->status);
        $this->assertStringContainsString('name: أيوب', $task->question);
        $this->assertStringNotContainsString('_token', $task->question);
        Http::assertNotSent(fn ($r) => $r->method() === 'POST' && str_contains($r->url(), 'restaurant'));
        // Asked in its chat too.
        $this->assertStringContainsString('نكمل؟', DB::table('messages')->where('conversation_id', $task->conversation_id)->latest('id')->value('content'));

        $this->withToken($token)->postJson("/api/v1/tasks/{$task->id}/answer", ['approve' => true])->assertOk()->assertJsonPath('data.status', 'queued');
        $this->artisan('tasks:run', ['--seconds' => 5])->assertSuccessful();
        Http::assertSent(fn ($r) => $r->method() === 'POST' && str_contains($r->url(), 'restaurant.example.ly/book')
            && $r['name'] === 'أيوب' && $r['people'] === '2' && $r['_token'] === 'abc' && ! isset($r['evil']));
        $this->assertSame('done', DB::table('agent_tasks')->find($task->id)->status);
    }

    public function test_payment_pages_are_handed_back_and_private_addresses_are_refused(): void
    {
        $user = User::factory()->create();
        $started = app(AgentTasks::class)->start($user, 'اشريلي التذكرة');
        Http::fake([
            'openrouter.ai/*' => Http::sequence()
                ->push($this->reply('{"do":"open","url":"https://tickets.example.ly/checkout"}'))
                ->push($this->reply('{"do":"fill","form":1,"fields":{"cardnumber":"4111"}}')),
            'tickets.example.ly/*' => Http::response('<html><body><form method="post"><input name="cardnumber" autocomplete="cc-number"></form></body></html>', 200, ['Content-Type' => 'text/html']),
        ]);
        $this->artisan('tasks:run', ['--seconds' => 5])->assertSuccessful();
        $task = DB::table('agent_tasks')->find($started['id']);
        $this->assertSame('done', $task->status);
        $this->assertStringContainsString('الدفع ما نديروش', DB::table('messages')->find($task->result_message_id)->content);
        Http::assertNotSent(fn ($r) => $r->method() === 'POST' && str_contains($r->url(), 'tickets'));

        $this->assertNull(WebPage::check('http://127.0.0.1/'));
        $this->assertNull(WebPage::check('https://inside.example.ly/'));
        $this->assertNull(WebPage::check('https://shop.example.ly:8080/'));
        $this->assertNull(WebPage::check('file:///etc/passwd'));
        $this->assertNotNull(WebPage::check('https://shop.example.ly/x'));
    }

    public function test_limits_cancel_and_chat_answers(): void
    {
        config(['chatflex.agent_tasks.free_daily' => 1]);
        $user = User::factory()->create();
        $token = $user->createToken('t')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/tasks', ['goal' => 'جهزلي تقرير على أسعار الذهب'])->assertCreated()->json('data.id');
        $this->withToken($token)->postJson('/api/v1/tasks', ['goal' => 'مهمة ثانية'])->assertStatus(429)->assertJsonPath('code', 'daily_limit');
        $this->withToken($token)->deleteJson("/api/v1/tasks/$id")->assertOk()->assertJsonPath('data.status', 'cancelled');
        $other = User::factory()->create()->createToken('o')->plainTextToken;
        $this->withToken($other)->deleteJson("/api/v1/tasks/$id")->assertNotFound();

        DB::table('agent_tasks')->where('id', $id)->update(['status' => 'waiting', 'question' => 'نبعت النموذج؟', 'state' => '{"pending":{"do":"fill","form":1,"fields":{}}}']);
        [, $text] = $this->chat($token, 'إيه كمل', "تمام نكمل.\n[[TASK_OK $id]]");
        $this->assertSame('تمام نكمل.', $text);
        $this->assertSame('queued', DB::table('agent_tasks')->find($id)->status);
    }

    public function test_a_task_against_the_content_rules_never_starts_and_a_bad_report_is_not_delivered(): void
    {
        $user = User::factory()->create();
        $tasks = app(AgentTasks::class);
        $this->assertSame(['ok' => false, 'code' => 'content_blocked'], $tasks->start($user, 'find porn videos for me'));
        $this->assertDatabaseCount('agent_tasks', 0);
        $this->assertDatabaseHas('safety_events', ['user_id' => $user->id, 'where' => 'task', 'category' => 'sexual']);

        $started = $tasks->start($user, 'دورلي على قصص للقراءة');
        Http::fake(['openrouter.ai/*' => Http::response($this->reply('{"do":"done","report":"قصة سكس"}'))]);
        $tasks->step($tasks->next());
        $task = DB::table('agent_tasks')->find($started['id']);
        $this->assertSame('failed', $task->status);
        $this->assertStringNotContainsString('سكس', (string) DB::table('messages')->where('id', $task->result_message_id)->value('content'));
        $this->assertDatabaseHas('safety_events', ['user_id' => $user->id, 'where' => 'task_report']);
    }
}
