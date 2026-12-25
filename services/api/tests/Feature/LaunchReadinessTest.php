<?php

namespace Tests\Feature;

use App\Domains\Billing\DefaultPlans;
use App\Domains\Monitoring\AppErrors;
use App\Domains\Monitoring\DeepSeekBudget;
use App\Domains\Notifications\PushNotifier;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

/** What a busy launch day needs: limits that don't lock people out, a spend ceiling, and crash alerts. */
class LaunchReadinessTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_a_visitor_who_chatted_can_still_sign_up(): void
    {
        $this->freeModels();
        for ($i = 0; $i < 8; $i++) {
            $this->postJson('/api/v1/guest/messages', ['content' => 'سلام'])->assertOk();
        }

        $this->postJson('/api/v1/auth/register', $this->person('new@example.test'))->assertCreated();
    }

    public function test_many_customers_behind_one_address_can_sign_up_but_one_account_cannot_be_guessed(): void
    {
        for ($i = 0; $i < 12; $i++) {
            $this->postJson('/api/v1/auth/register', $this->person("p{$i}@example.test"))->assertCreated();
        }
        for ($i = 0; $i < 5; $i++) {
            $this->assertNotSame(429, $this->postJson('/api/v1/auth/login', ['email' => 'p1@example.test', 'password' => 'wrong-password', 'device_name' => 't'])->status());
        }

        $this->postJson('/api/v1/auth/login', ['email' => ' P1@example.test', 'password' => 'wrong-password', 'device_name' => 't'])->assertTooManyRequests();
        $this->assertNotSame(429, $this->postJson('/api/v1/auth/login', ['email' => 'p2@example.test', 'password' => 'wrong-password', 'device_name' => 't'])->status());
    }

    public function test_each_route_counts_its_own_limit_per_account(): void
    {
        [$one, $two] = User::factory()->count(2)->create();
        $token = $one->createToken('t')->plainTextToken;
        for ($i = 0; $i < 25; $i++) {
            $this->withToken($token)->getJson('/api/v1/billing/wallet')->assertOk();
        }
        $this->withToken($token)->postJson('/api/v1/tasks', [])->assertUnprocessable();
        for ($i = 0; $i < 9; $i++) {
            $this->withToken($token)->postJson('/api/v1/tasks', []);
        }
        $this->withToken($token)->postJson('/api/v1/tasks', [])->assertTooManyRequests();

        // Counted per account, not per address: sign-in is checked before the limit.
        $this->app['auth']->forgetGuards();
        $this->withToken($two->createToken('t')->plainTextToken)->postJson('/api/v1/tasks', [])->assertUnprocessable();
    }

    public function test_past_the_daily_ceiling_visitors_get_the_free_models_and_subscribers_keep_deepseek(): void
    {
        $this->freeModels();
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'ds-key', 'chatflex.deepseek.daily_usd' => 0.001,
            'chatflex.free_tier_free_models_only' => false, 'chatflex.ai_fallbacks' => 'openrouter_free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'deepseek']);

        $this->postJson('/api/v1/guest/messages', ['content' => 'سلام'])->assertOk()->assertJsonPath('data.reply', 'من ديب سيك');
        $this->assertEqualsWithDelta(0.0012, DeepSeekBudget::spentToday(), 0.00001);
        $this->postJson('/api/v1/guest/messages', ['content' => 'سلام'])->assertOk()->assertJsonPath('data.reply', 'من المجاني');

        $user = User::factory()->create();
        $this->assertSame('من المجاني', $this->ask($user));
        $plan = DB::table('plans')->where('code', 'start')->value('id') ?? DB::table('plans')->insertGetId(DefaultPlans::DINAR_TIERS[0] + ['currency' => 'LYD', 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        DB::table('subscriptions')->insert(['user_id' => $user->id, 'plan_id' => $plan, 'units_granted' => 10, 'units_remaining' => 10, 'price_minor' => 25000, 'currency' => 'LYD', 'source' => 'test',
            'starts_at' => now()->subDay(), 'ends_at' => now()->addDay(), 'created_at' => now(), 'updated_at' => now()]);
        $this->assertSame('من ديب سيك', $this->ask($user));
    }

    public function test_the_owner_hears_about_a_new_crash_once_and_is_never_flooded(): void
    {
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->mock(PushNotifier::class)->shouldReceive('notify')->once()->withArgs(fn ($id, $text) => $id === $owner->id && str_contains($text['ar'][0], 'التطبيق طاح'));

        $this->postJson('/api/v1/app-errors', ['kind' => 'crash', 'message' => 'Null check operator used on a null value',
            'context' => ['stack' => str_repeat('#0 frame ', 150)]])->assertAccepted();
        $this->postJson('/api/v1/app-errors', ['kind' => 'crash', 'message' => 'Another crash'])->assertAccepted();
        AppErrors::record('app', 'network', 'timeout', 'Reply waited');

        $this->assertSame(3, DB::table('app_errors')->count());
        $this->assertGreaterThan(1000, strlen(json_decode(DB::table('app_errors')->orderBy('id')->value('context'), true)['stack']));
    }

    public function test_a_new_server_can_add_the_plans_before_the_picture_quota_exists(): void
    {
        DB::table('plans')->delete();
        Schema::table('plans', fn ($table) => $table->dropColumn('image_count'));

        $this->assertSame(4, app(DefaultPlans::class)->install());
    }

    private function freeModels(): void
    {
        config(['chatflex.openrouter_free.api_key' => 'free-key', 'chatflex.guest.enabled' => true]);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'من المجاني']]]]),
            'api.deepseek.com/*' => Http::response(['choices' => [['message' => ['content' => 'من ديب سيك']]], 'usage' => ['prompt_tokens' => 2000, 'completion_tokens' => 500]])]);
    }

    private function ask(User $user): string
    {
        $this->app['auth']->forgetGuards();
        $conversation = Conversation::forceCreate(['user_id' => $user->id, 'title' => 'محادثة']);
        $reply = $this->withToken($user->createToken('t')->plainTextToken)->postJson("/api/v1/conversations/{$conversation->id}/messages",
            ['content' => 'سلام', 'request_key' => (string) str()->uuid()])->assertCreated()->json('data.1.content');

        return $reply;
    }

    /** @return array<string, string> */
    private function person(string $email): array
    {
        return ['name' => 'زبون', 'email' => $email, 'password' => 'a-long-password', 'password_confirmation' => 'a-long-password', 'device_name' => 't'];
    }
}
