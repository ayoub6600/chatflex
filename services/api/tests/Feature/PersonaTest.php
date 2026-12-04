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

    public function test_the_chosen_mode_reaches_the_provider_and_unknown_modes_are_refused(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'Good morning']]],
            'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 4]])]);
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
}
