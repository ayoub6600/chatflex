<?php

namespace Tests\Feature;

use App\Domains\Billing\Wallet;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Illuminate\Testing\TestResponse;
use Tests\TestCase;

class VoiceAllowanceTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function send(string $token, int $conversation, string $mode): TestResponse
    {
        return $this->withToken($token)->postJson("/api/v1/conversations/{$conversation}/messages", [
            'content' => 'شن الجو اليوم؟', 'request_key' => (string) Str::uuid(), 'mode' => $mode,
        ]);
    }

    public function test_free_accounts_get_limited_voice_time_then_must_subscribe(): void
    {
        config(['chatflex.speech.free_voice_seconds' => 2]);
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);

        $this->withToken($token)->getJson('/api/v1/voice/config')->assertOk()
            ->assertJsonPath('data.allowance.limited', true)->assertJsonPath('data.allowance.seconds_left', 2)
            ->assertJsonPath('data.allowance.free_seconds', 2);

        $this->send($token, $conversation->id, 'voice')->assertCreated();
        $this->assertGreaterThanOrEqual(2, DB::table('voice_usage_daily')->where('user_id', $user->id)->value('seconds'));
        $this->withToken($token)->getJson('/api/v1/voice/config')->assertJsonPath('data.allowance.seconds_left', 0);

        $this->send($token, $conversation->id, 'voice')->assertStatus(402)->assertJsonPath('code', 'voice_limit');
        $this->assertSame(1, DB::table('conversation_requests')->where('conversation_id', $conversation->id)->count());
        // Typing still works; only the voice conversation is limited.
        $this->send($token, $conversation->id, 'text')->assertCreated();

        $this->travel(1)->days();
        $this->send($token, $conversation->id, 'voice')->assertCreated();
    }

    public function test_subscribers_and_the_owner_are_not_limited(): void
    {
        config(['chatflex.speech.free_voice_seconds' => 0]);
        $subscriber = User::factory()->create();
        $planId = DB::table('plans')->insertGetId(['code' => 'monthly', 'name_ar' => 'شهري', 'name_en' => 'Monthly', 'price_minor' => 1000,
            'currency' => 'LYD', 'period_days' => 30, 'message_units' => 100, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        DB::transaction(fn () => app(Wallet::class)->grant($subscriber->id, DB::table('plans')->find($planId), 'manual', 'test', null));
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();

        foreach ([$subscriber, $owner] as $user) {
            // Each account authenticates afresh; the guard otherwise keeps the previous user.
            $this->app['auth']->forgetGuards();
            $token = $user->createToken('mobile')->plainTextToken;
            $conversation = Conversation::factory()->create(['user_id' => $user->id]);
            $this->withToken($token)->getJson('/api/v1/voice/config')->assertJsonPath('data.allowance.limited', false)
                ->assertJsonPath('data.allowance.seconds_left', null);
            $this->send($token, $conversation->id, 'voice')->assertCreated();
        }
        $this->assertDatabaseCount('voice_usage_daily', 0);
    }
}
