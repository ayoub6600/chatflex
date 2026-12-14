<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class PersonalMemoryTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function provider(string $reply): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => $reply]]],
            'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 4]])]);
    }

    private function chat(string $token, string $title = 'سوالف'): int
    {
        return $this->withToken($token)->postJson('/api/v1/conversations', ['title' => $title, 'request_key' => fake()->uuid()])->json('data.id');
    }

    public function test_memory_is_off_until_the_customer_turns_it_on_and_nothing_is_saved_meanwhile(): void
    {
        $this->provider("ربي يوفقه!\n[[ME: خوه أحمد عنده امتحان الخميس || كيف مشى امتحان أحمد؟]]");
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->withToken($token)->getJson('/api/v1/memory')->assertOk()->assertJsonPath('data.enabled', false)->assertJsonPath('data.items', []);
        $id = $this->chat($token);

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'خوي أحمد عنده امتحان الخميس', 'request_key' => fake()->uuid()])
            ->assertCreated()->assertJsonPath('data.1.content', 'ربي يوفقه!')->assertJsonPath('meta.remembered', 0);
        $this->assertSame(0, DB::table('user_memories')->count());
        Http::assertSent(fn ($request) => ! str_contains($request['messages'][0]['content'], 'ذاكرة الزبون'));
    }

    public function test_with_consent_facts_are_saved_hidden_from_the_reply_and_sent_back_in_later_chats(): void
    {
        $this->provider("ربي يوفقه!\n[[ME: خوه أحمد عنده امتحان الخميس || كيف مشى امتحان أحمد؟]]\n[[ME: ساكن في مصراتة]]");
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $this->withToken($token)->patchJson('/api/v1/memory', ['enabled' => true])->assertOk()->assertJsonPath('data.enabled', true);
        $id = $this->chat($token);

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'أنا من مصراتة وخوي أحمد عنده امتحان', 'request_key' => fake()->uuid()])
            ->assertCreated()->assertJsonPath('data.1.content', 'ربي يوفقه!')->assertJsonPath('meta.remembered', 2);
        $this->assertSame(2, DB::table('user_memories')->where('user_id', $user->id)->count());

        // Not asked in the same sitting; a later chat opens with it, once.
        $this->withToken($token)->getJson('/api/v1/memory')->assertJsonPath('data.opener', null);
        $this->travel(7)->hours();
        $opener = $this->withToken($token)->getJson('/api/v1/memory')->assertJsonPath('data.opener.text', 'كيف مشى امتحان أحمد؟')->json('data.opener.id');

        $second = $this->chat($token, 'جديدة');
        $this->withToken($token)->postJson("/api/v1/conversations/{$second}/messages", ['content' => 'الحمد لله نجح', 'request_key' => fake()->uuid(), 'opener' => $opener])->assertCreated();
        Http::assertSent(fn ($request) => str_contains($request['messages'][0]['content'], 'ساكن في مصراتة')
            && str_contains(collect($request['messages'])->pluck('content')->implode("\n"), 'كيف مشى امتحان أحمد؟'));
        $this->withToken($token)->getJson('/api/v1/memory')->assertJsonPath('data.opener', null);
    }

    public function test_the_customer_can_add_edit_delete_and_clear_and_nobody_else_can_touch_it(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $other = User::factory()->create()->createToken('mobile')->plainTextToken;

        $this->withToken($token)->postJson('/api/v1/memory/items', ['content' => 'نحب القهوة بدون سكر'])->assertCreated();
        $this->withToken($token)->postJson('/api/v1/memory/items', ['content' => 'نحب القهوة بدون سكر!'])->assertOk()->assertJsonCount(1, 'data.items');
        $id = DB::table('user_memories')->value('id');

        $this->app['auth']->forgetGuards();
        $this->withToken($other)->patchJson("/api/v1/memory/items/{$id}", ['content' => 'x y'])->assertNotFound();
        $this->withToken($other)->deleteJson("/api/v1/memory/items/{$id}")->assertNotFound();
        $this->app['auth']->forgetGuards();
        $this->withToken($token)->patchJson("/api/v1/memory/items/{$id}", ['content' => 'نحب القهوة بالحليب'])->assertOk()
            ->assertJsonPath('data.items.0.content', 'نحب القهوة بالحليب');
        $this->withToken($token)->deleteJson("/api/v1/memory/items/{$id}")->assertOk()->assertJsonCount(0, 'data.items');

        $this->withToken($token)->postJson('/api/v1/memory/items', ['content' => 'من بنغازي']);
        $this->withToken($token)->postJson('/api/v1/memory/items', ['content' => 'بنتي اسمها مريم']);
        $this->withToken($token)->deleteJson('/api/v1/memory/items')->assertOk()->assertJsonCount(0, 'data.items');
    }

    public function test_asking_to_forget_removes_the_matching_note(): void
    {
        $this->provider('خلاص نسيتها 👍 [[FORGET: مصراتة]]');
        $user = User::factory()->create(['memory_enabled' => true]);
        $token = $user->createToken('mobile')->plainTextToken;
        $this->withToken($token)->postJson('/api/v1/memory/items', ['content' => 'ساكن في مصراتة']);
        $this->withToken($token)->postJson('/api/v1/memory/items', ['content' => 'يحب الكورة']);
        $id = $this->chat($token);

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'انسى وين ساكن', 'request_key' => fake()->uuid()])
            ->assertCreated()->assertJsonPath('data.1.content', 'خلاص نسيتها 👍');
        $this->assertSame(['يحب الكورة'], DB::table('user_memories')->pluck('content')->all());
    }
}
