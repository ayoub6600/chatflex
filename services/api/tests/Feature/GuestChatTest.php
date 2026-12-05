<?php

namespace Tests\Feature;

use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class GuestChatTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.openrouter_free.api_key' => 'free-key', 'chatflex.openrouter_free.model' => 'openrouter/free',
            'chatflex.guest.enabled' => true, 'chatflex.guest.daily_limit' => 2]);
    }

    public function test_a_visitor_gets_a_free_reply_with_the_owners_knowledge_and_nothing_is_saved(): void
    {
        DB::table('dialect_lessons')->insert(['phrase' => 'معلومة من صاحب المنصة', 'guidance' => 'عندنا تطبيق مشوار في مصراتة',
            'source' => 'knowledge', 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'أهلين بيك']]]])]);

        $this->postJson('/api/v1/guest/messages', ['content' => 'سلام', 'history' => [
            ['role' => 'user', 'content' => 'قبل'], ['role' => 'assistant', 'content' => 'هلا'],
        ]])->assertOk()->assertJsonPath('data.reply', 'أهلين بيك');

        Http::assertSent(fn ($request) => str_contains($request['messages'][0]['content'], 'مشوار في مصراتة')
            && str_contains($request['messages'][0]['content'], 'زائر') && count($request['messages']) === 4);
        $this->assertSame(0, DB::table('messages')->count());
    }

    public function test_the_daily_cap_and_a_missing_free_key_stop_it(): void
    {
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'باهي']]]])]);
        $this->postJson('/api/v1/guest/messages', ['content' => 'واحد'])->assertOk();
        $this->postJson('/api/v1/guest/messages', ['content' => 'زوز'])->assertOk();
        $this->postJson('/api/v1/guest/messages', ['content' => 'ثلاثة'])->assertStatus(429)->assertJsonPath('code', 'guest_busy');

        config(['chatflex.openrouter_free.api_key' => null]);
        $this->postJson('/api/v1/guest/messages', ['content' => 'سلام'])->assertStatus(503)->assertJsonPath('code', 'guest_unavailable');
    }
}
