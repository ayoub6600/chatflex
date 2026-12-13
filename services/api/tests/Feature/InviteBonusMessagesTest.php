<?php

namespace Tests\Feature;

use App\Domains\Billing\Referrals;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Illuminate\Testing\TestResponse;
use Tests\TestCase;

class InviteBonusMessagesTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key',
            'chatflex.openrouter_free.model' => 'openrouter/free', 'chatflex.free_tier_rescue' => '']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => null, 'account_daily_limit' => 1, 'platform_daily_limit' => 100]);
        Http::preventStrayRequests();
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'هلا بيك']]]])]);
    }

    public function test_friend_gets_a_welcome_gift_and_inviter_earns_messages_once_the_friend_chats(): void
    {
        $inviter = User::factory()->create();
        $friend = User::factory()->create(['name' => 'سالم علي']);
        $code = app(Referrals::class)->codeFor($inviter->id);

        $this->signedIn($inviter)->getJson('/api/v1/referral')->assertOk()
            ->assertJsonPath('data.share_url', url('/i/'.$code))
            ->assertJsonPath('data.friend_messages', 10)->assertJsonPath('data.inviter_messages', 20)
            ->assertJsonPath('data.bonus_messages', 0);
        $this->signedIn($friend)->postJson('/api/v1/referral', ['code' => $code])->assertCreated()->assertJsonPath('data.bonus_messages', 10);
        // Only joining earns the inviter nothing yet.
        $this->assertSame(0, (int) DB::table('users')->where('id', $inviter->id)->value('bonus_messages'));

        $conversation = Conversation::factory()->create(['user_id' => $friend->id]);
        $this->send($friend, $conversation)->assertCreated();
        $this->send($friend, $conversation)->assertCreated();
        $this->assertSame(9, (int) DB::table('users')->where('id', $friend->id)->value('bonus_messages'));

        $this->signedIn($inviter)->getJson('/api/v1/referral')->assertJsonPath('data.bonus_messages', 20)
            ->assertJsonPath('data.activated', 1)->assertJsonPath('data.messages_earned', 20);
        // The counter in the usage sheet shows the extra messages.
        $this->signedIn($friend)->getJson('/api/v1/usage')->assertJsonPath('data.daily_requests.used', 1)
            ->assertJsonPath('data.daily_requests.bonus', 9);
    }

    public function test_extra_messages_run_out_and_the_inviter_gift_is_capped_each_month(): void
    {
        config(['chatflex.referral.friend_messages' => 1, 'chatflex.referral.monthly_rewarded_friends' => 1]);
        $inviter = User::factory()->create();
        $code = app(Referrals::class)->codeFor($inviter->id);
        foreach ([1, 2] as $round) {
            $friend = User::factory()->create();
            app(Referrals::class)->join($friend->id, $code);
            $conversation = Conversation::factory()->create(['user_id' => $friend->id]);
            $this->send($friend, $conversation)->assertCreated();
            $this->send($friend, $conversation)->assertCreated();
            $this->send($friend, $conversation)->assertTooManyRequests()->assertJsonPath('code', 'account_daily_limit');
        }
        // Two friends chatted, but only one earns the inviter messages this month.
        $this->assertSame(20, (int) DB::table('users')->where('id', $inviter->id)->value('bonus_messages'));
        $this->assertSame(2, DB::table('referrals')->whereNotNull('activated_at')->count());
    }

    public function test_invite_link_opens_the_web_app_with_the_code(): void
    {
        $this->get('/i/cfabc234')->assertRedirect('/app/?ref=CFABC234');
    }

    private function signedIn(User $user): static
    {
        $this->app['auth']->forgetGuards();

        return $this->withToken($user->createToken('test')->plainTextToken);
    }

    private function send(User $user, Conversation $conversation): TestResponse
    {
        return $this->signedIn($user)->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'هلا', 'request_key' => (string) Str::uuid()]);
    }
}
