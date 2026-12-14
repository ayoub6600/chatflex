<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class PersonaTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function fakeProvider(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'Good morning']]],
            'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 4]])]);
    }

    public function test_the_chosen_mode_reaches_the_provider_and_unknown_modes_are_refused(): void
    {
        $this->fakeProvider();
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'ترجمة', 'request_key' => 'aa64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'صباح الخير', 'request_key' => '5c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15', 'persona' => 'translator',
        ])->assertCreated();
        Http::assertSent(fn ($request) => str_contains($request['messages'][0]['content'], 'أنت توا مترجم'));

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'سلام', 'request_key' => '6c6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15', 'persona' => 'pirate',
        ])->assertUnprocessable();
    }

    public function test_the_personality_stays_with_its_chat_until_changed(): void
    {
        $this->fakeProvider();
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'ضحك', 'request_key' => fake()->uuid()])->json('data.id');
        $other = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'شغل', 'request_key' => fake()->uuid()])->json('data.id');

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'نكتة', 'request_key' => fake()->uuid(), 'persona' => 'joker'])
            ->assertCreated()->assertJsonPath('meta.persona', 'joker');
        // The next message without a persona keeps the chat's personality.
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'وحدة ثانية', 'request_key' => fake()->uuid()])->assertCreated();
        Http::assertSentCount(2);
        Http::assertSent(fn ($request) => str_contains($request['messages'][0]['content'], 'مزّاح ليبي') && collect($request['messages'])->last()['content'] === 'وحدة ثانية');

        $this->withToken($token)->patchJson("/api/v1/conversations/{$other}", ['persona' => 'sheikh'])->assertOk()->assertJsonPath('data.persona', 'sheikh');
        $list = collect($this->withToken($token)->getJson('/api/v1/conversations')->json('data'))->keyBy('id');
        $this->assertSame('joker', $list[$id]['persona']);
        $this->assertSame('sheikh', $list[$other]['persona']);

        $this->withToken($token)->patchJson("/api/v1/conversations/{$other}", ['persona' => 'chat'])->assertJsonPath('data.persona', 'chat');
        $this->assertNull(DB::table('conversations')->where('id', $other)->value('persona'));
    }
}
