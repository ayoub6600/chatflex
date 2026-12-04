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

    private function subscribe(User $user, int $voiceMinutes): int
    {
        $planId = DB::table('plans')->insertGetId(['code' => 'monthly-'.$voiceMinutes, 'name_ar' => 'شهري', 'name_en' => 'Monthly', 'price_minor' => 1000,
            'currency' => 'LYD', 'period_days' => 30, 'message_units' => 100, 'voice_minutes' => $voiceMinutes, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);

        return DB::transaction(fn () => app(Wallet::class)->grant($user->id, DB::table('plans')->find($planId), 'manual', 'test', null));
    }

    public function test_free_accounts_get_limited_voice_time_then_must_subscribe(): void
    {
        config(['chatflex.speech.free_voice_seconds' => 2]);
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);

        $this->withToken($token)->getJson('/api/v1/voice/config')->assertOk()
            ->assertJsonPath('data.allowance.limited', true)->assertJsonPath('data.allowance.seconds_left', 2)
            ->assertJsonPath('data.allowance.free_seconds', 2)->assertJsonPath('data.allowance.plan_seconds_left', 0)
            ->assertJsonPath('data.allowance.tier', 'standard')->assertJsonPath('data.allowance.reduced', false)
            ->assertJsonPath('data.allowance.blocked', false);

        $this->send($token, $conversation->id, 'voice')->assertCreated();
        $this->assertGreaterThanOrEqual(2, DB::table('voice_usage_daily')->where('user_id', $user->id)->value('seconds'));
        $this->withToken($token)->getJson('/api/v1/voice/config')->assertJsonPath('data.allowance.seconds_left', 0)
            ->assertJsonPath('data.allowance.blocked', true);

        $this->send($token, $conversation->id, 'voice')->assertStatus(402)->assertJsonPath('code', 'voice_limit');
        $this->assertSame(1, DB::table('conversation_requests')->where('conversation_id', $conversation->id)->count());
        // Typing still works; only the voice conversation is limited.
        $this->send($token, $conversation->id, 'text')->assertCreated();

        $this->travel(1)->days();
        $this->send($token, $conversation->id, 'voice')->assertCreated();
    }

    public function test_after_the_free_minutes_voice_uses_the_plan_minutes_until_they_run_out(): void
    {
        config(['chatflex.speech.free_voice_seconds' => 0]);
        $user = User::factory()->create();
        $subscription = $this->subscribe($user, 1);
        $token = $user->createToken('mobile')->plainTextToken;
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);

        $this->withToken($token)->getJson('/api/v1/voice/config')->assertJsonPath('data.allowance.seconds_left', 60)
            ->assertJsonPath('data.allowance.plan_seconds_left', 60)->assertJsonPath('data.allowance.tier', 'premium');
        $this->send($token, $conversation->id, 'voice')->assertCreated();
        $left = (int) DB::table('subscriptions')->where('id', $subscription)->value('voice_seconds_remaining');
        $this->assertLessThan(60, $left);
        $this->assertGreaterThanOrEqual(0, $left);

        // Out of plan minutes: a subscriber keeps talking, on the standard voice.
        DB::table('subscriptions')->where('id', $subscription)->update(['voice_seconds_remaining' => 0]);
        $this->withToken($token)->getJson('/api/v1/voice/config')->assertJsonPath('data.allowance.blocked', false)
            ->assertJsonPath('data.allowance.tier', 'standard')->assertJsonPath('data.allowance.reduced', true);
        $this->send($token, $conversation->id, 'voice')->assertCreated();

        // Once the subscription ends, the account is back to the free minutes only.
        $this->travel(31)->days();
        $this->withToken($token)->getJson('/api/v1/voice/config')->assertJsonPath('data.allowance.blocked', true)
            ->assertJsonPath('data.allowance.reduced', false);
        $this->send($token, $conversation->id, 'voice')->assertStatus(402)->assertJsonPath('code', 'voice_limit');
    }

    public function test_the_owner_is_not_limited(): void
    {
        config(['chatflex.speech.free_voice_seconds' => 0]);
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $token = $owner->createToken('mobile')->plainTextToken;
        $conversation = Conversation::factory()->create(['user_id' => $owner->id]);

        $this->withToken($token)->getJson('/api/v1/voice/config')->assertJsonPath('data.allowance.limited', false)
            ->assertJsonPath('data.allowance.seconds_left', null);
        $this->send($token, $conversation->id, 'voice')->assertCreated();
        $this->assertDatabaseCount('voice_usage_daily', 0);
    }
}
