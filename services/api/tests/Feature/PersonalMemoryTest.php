<?php

namespace Tests\Feature;

use App\Domains\Memory\PersonalMemory;
use App\Domains\Notifications\ApnsClient;
use App\Domains\Notifications\PushNotifier;
use App\Models\User;
use Carbon\CarbonImmutable;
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

    public function test_life_memory_sets_reminders_by_itself_and_the_phone_gets_them_on_time(): void
    {
        $sent = new \ArrayObject;
        $this->app->instance(PushNotifier::class, new class($sent) extends PushNotifier
        {
            public function __construct(private \ArrayObject $log)
            {
                parent::__construct(new ApnsClient);
            }

            public function notify(int $userId, array $text, array $data = []): void
            {
                $this->log[] = [$userId, $text['ar'][1], $data['screen']];
            }
        });
        $this->travelTo(CarbonImmutable::parse('2026-12-19 10:00', 'Africa/Tripoli'));
        $this->provider("ربي يسهّل! حطيتلك تذكير ⏰\n[[REMIND: 2026-12-21 08:00 || موعد طبيب الأسنان بعد ساعة 🦷]]\n[[REMIND: 2027-03-05 || عيد ميلاد أمك اليوم 🎂 || yearly]]");
        $user = User::factory()->create(['memory_enabled' => true]);
        $token = $user->createToken('mobile')->plainTextToken;
        $id = $this->chat($token);

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'عندي طبيب أسنان الاثنين الساعة 9، وعيد ميلاد أمي 5 مارس', 'request_key' => fake()->uuid()])
            ->assertCreated()->assertJsonPath('data.1.content', 'ربي يسهّل! حطيتلك تذكير ⏰')->assertJsonPath('meta.remembered', 2);
        Http::assertSent(fn ($request) => str_contains($request['messages'][0]['content'], 'ذاكرة الحياة')
            && str_contains($request['messages'][0]['content'], '2026-12-19'));
        $items = collect($this->withToken($token)->getJson('/api/v1/memory')->assertOk()->json('data.items'));
        $this->assertSame('2026-12-21 08:00', $items->firstWhere('content', 'موعد طبيب الأسنان بعد ساعة 🦷')['remind_at']);
        $this->assertSame(['2027-03-05 09:00', 'yearly'], [$items->firstWhere('content', 'عيد ميلاد أمك اليوم 🎂')['remind_at'], $items->firstWhere('content', 'عيد ميلاد أمك اليوم 🎂')['repeat']]);

        $this->artisan('memory:remind')->assertSuccessful();
        $this->assertCount(0, $sent, 'not yet');
        $this->travelTo(CarbonImmutable::parse('2026-12-21 08:00:30', 'Africa/Tripoli'));
        $this->artisan('memory:remind')->assertSuccessful();
        $this->artisan('memory:remind')->assertSuccessful();
        $this->assertSame([[$user->id, 'موعد طبيب الأسنان بعد ساعة 🦷', 'memory']], $sent->getArrayCopy(), 'sent once');

        // A birthday comes back every year.
        $this->travelTo(CarbonImmutable::parse('2027-03-05 09:01', 'Africa/Tripoli'));
        $this->artisan('memory:remind')->assertSuccessful();
        $this->assertCount(2, $sent);
        $this->assertSame('2028-03-05 09:00', collect(app(PersonalMemory::class)->items($user->id))->firstWhere('content', 'عيد ميلاد أمك اليوم 🎂')['remind_at']);

        // Memory turned off: nothing more reaches the phone.
        $user->forceFill(['memory_enabled' => false])->save();
        $this->travelTo(CarbonImmutable::parse('2028-03-05 09:01', 'Africa/Tripoli'));
        $this->artisan('memory:remind')->assertSuccessful();
        $this->assertCount(2, $sent);
    }

    public function test_reminder_times(): void
    {
        $this->travelTo(CarbonImmutable::parse('2026-12-19 10:00', 'Africa/Tripoli'));
        $this->assertSame('2026-12-19 12:00', PersonalMemory::parseWhen('+2h')?->format('Y-m-d H:i'));
        $this->assertSame('2026-12-19 10:30', PersonalMemory::parseWhen('+30m')?->format('Y-m-d H:i'));
        $this->assertSame('2026-12-22 10:00', PersonalMemory::parseWhen('+3d')?->format('Y-m-d H:i'));
        $this->assertSame('2026-12-21 09:00', PersonalMemory::parseWhen('2026-12-21')?->format('Y-m-d H:i'));
        $this->assertSame('2027-01-05 07:30', PersonalMemory::parseWhen('٢٠٢٧-٠١-٠٥ ٠٧:٣٠')?->format('Y-m-d H:i'));
        $this->assertNull(PersonalMemory::parseWhen('2026-12-19 09:00'), 'past');
        $this->assertNull(PersonalMemory::parseWhen('2029-01-01'), 'too far');
        $this->assertNull(PersonalMemory::parseWhen('بكرة'));
    }
}
