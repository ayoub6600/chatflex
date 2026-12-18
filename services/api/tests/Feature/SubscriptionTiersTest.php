<?php

namespace Tests\Feature;

use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Providers\BedrockProvider;
use App\Domains\Billing\DefaultPlans;
use App\Domains\Billing\Wallet;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Illuminate\Testing\TestResponse;
use RuntimeException;
use Tests\TestCase;

class SubscriptionTiersTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const NOVA = 'bedrock-runtime.us-east-1.amazonaws.com/model/global.amazon.nova-2-lite-v1%3A0/converse';

    public function test_default_tiers_install_once_and_keep_owner_edits(): void
    {
        $this->assertSame(4, app(DefaultPlans::class)->install());
        DB::table('plans')->where('code', 'monthly')->update(['price_minor' => 17000]);
        $this->assertSame(0, app(DefaultPlans::class)->install());

        $plans = DB::table('plans')->orderBy('price_minor')->get()->keyBy('code');
        $this->assertSame(['weekly', 'monthly', 'plus', 'business'], $plans->keys()->all());
        $this->assertSame(17000, (int) $plans['monthly']->price_minor);
        $this->assertSame([150, 15, 'deepseek'], [(int) $plans['weekly']->message_units, (int) $plans['weekly']->voice_minutes, $plans['weekly']->provider]);
        $this->assertSame('bedrock', $plans['plus']->provider);
        $this->assertSame(10, (int) DB::table('ai_runtime_settings')->value('account_daily_limit'));

        $public = $this->getJson('/api/v1/billing/plans')->assertOk()->assertJsonCount(4, 'data')
            ->assertJsonPath('data.0.voice_minutes', 15)->json('data.0');
        $this->assertArrayNotHasKey('provider', $public);
    }

    public function test_free_customers_only_reach_free_models_and_get_the_subscribe_card_at_the_limit(): void
    {
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'ds-key', 'chatflex.openrouter_free.api_key' => 'or-key',
            'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['account_daily_limit' => 1]);
        Http::preventStrayRequests();
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'مجاني']]]])]);
        [, $token, $conversation] = $this->customer();

        $this->send($token, $conversation)->assertCreated()->assertJsonPath('meta.provider', 'openrouter_free');
        $this->send($token, $conversation)->assertTooManyRequests()->assertJsonPath('code', 'account_daily_limit')->assertJsonPath('upgrade', true);
        Http::assertSentCount(1);
        Http::assertNotSent(fn ($request) => str_contains($request->url(), 'deepseek'));
    }

    public function test_when_the_free_models_fail_a_free_customer_is_answered_by_deepseek(): void
    {
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'ds-key', 'chatflex.openrouter_free.api_key' => 'or-key',
            'chatflex.openrouter_free.model' => 'openrouter/free']);
        Http::preventStrayRequests();
        Http::fake(['openrouter.ai/*' => Http::response(['error' => 'busy'], 503),
            'api.deepseek.com/*' => Http::response(['choices' => [['message' => ['content' => 'رد احتياطي']]]])]);
        [, $token, $conversation] = $this->customer();

        $this->send($token, $conversation)->assertCreated()->assertJsonPath('data.1.content', 'رد احتياطي');

        config(['chatflex.free_tier_rescue' => '']);
        $this->send($token, $conversation)->assertStatus(503);
    }

    public function test_plus_subscribers_are_answered_by_amazon_without_the_free_daily_cap(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.bedrock.api_key' => 'aws-key']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['account_daily_limit' => 1, 'platform_daily_limit' => 1]);
        Http::preventStrayRequests();
        Http::fake([self::NOVA => Http::response(['output' => ['message' => ['role' => 'assistant', 'content' => [['text' => 'من أمازون']]]],
            'usage' => ['inputTokens' => 20, 'outputTokens' => 4]])]);
        [$user, $token, $conversation] = $this->customer();
        app(DefaultPlans::class)->install();
        DB::transaction(fn () => app(Wallet::class)->grant($user->id, DB::table('plans')->where('code', 'plus')->first(), 'manual', 'test', null));

        $this->send($token, $conversation)->assertCreated()->assertJsonPath('meta.provider', 'bedrock')->assertJsonPath('data.1.content', 'من أمازون');
        $this->send($token, $conversation)->assertCreated();

        $this->assertSame(1498, (int) DB::table('subscriptions')->value('units_remaining'));
        $this->assertSame(0, DB::table('ai_daily_attempts')->sum('attempts'));
        $this->withToken($token)->getJson('/api/v1/billing/wallet')->assertOk()->assertJsonPath('data.voice_minutes_remaining', 150);
        Http::assertSent(fn ($request) => $request->hasHeader('Authorization', 'Bearer aws-key')
            && $request['inferenceConfig']['maxTokens'] === 512 && $request['messages'][0]['role'] === 'user');
    }

    public function test_a_tier_without_a_server_key_falls_back_to_the_platform_provider(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.bedrock.api_key' => null]);
        Http::preventStrayRequests();
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'احتياطي']]]])]);
        [$user, $token, $conversation] = $this->customer();
        app(DefaultPlans::class)->install();
        DB::transaction(fn () => app(Wallet::class)->grant($user->id, DB::table('plans')->where('code', 'plus')->first(), 'manual', 'test', null));

        $this->send($token, $conversation)->assertCreated()->assertJsonPath('meta.provider', 'openrouter_free');
    }

    public function test_bedrock_joins_same_side_turns_and_rejects_non_amazon_models(): void
    {
        config(['chatflex.bedrock.api_key' => 'aws-key', 'chatflex.bedrock.model' => 'global.amazon.nova-2-lite-v1:0']);
        Http::fake([self::NOVA => Http::response(['output' => ['message' => ['content' => [['text' => 'تمام']]]]])]);

        $result = (new BedrockProvider(256))->respond(new AiRequest(message: 'كيفك؟', context: [
            'system' => 'تكلم بالليبي', 'messages' => [['role' => 'assistant', 'content' => 'أهلا'], ['role' => 'user', 'content' => 'سلام'], ['role' => 'user', 'content' => 'نعاود']],
        ]));

        $this->assertSame('تمام', $result->text);
        Http::assertSent(fn ($request) => $request['system'] === [['text' => 'تكلم بالليبي']] && count($request['messages']) === 1
            && $request['messages'][0]['content'][0]['text'] === "سلام\n\nنعاود\n\nكيفك؟" && $request['inferenceConfig']['maxTokens'] === 256);

        config(['chatflex.bedrock.model' => 'anthropic.claude-model']);
        $this->expectException(RuntimeException::class);
        (new BedrockProvider)->respond(new AiRequest(message: 'hi'));
    }

    public function test_owner_sets_a_tier_provider_and_voice_minutes(): void
    {
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->actingAs($owner, 'web');
        $plan = ['code' => 'gold', 'name_ar' => 'ذهبية', 'name_en' => 'Gold', 'price_minor' => 45000, 'period_days' => 30,
            'message_units' => 2000, 'active' => true, 'voice_minutes' => 200, 'provider' => 'bedrock'];

        $this->postJson('/admin/api/billing/plans', $plan)->assertCreated()->assertJsonPath('data.provider', 'bedrock')->assertJsonPath('data.voice_minutes', 200);
        $this->postJson('/admin/api/billing/plans', ['code' => 'bad', 'provider' => 'mock'] + $plan)->assertUnprocessable()->assertJsonValidationErrors('provider');
    }

    /** @return array{0: User, 1: string, 2: Conversation} */
    private function customer(): array
    {
        $user = User::factory()->create();

        return [$user, $user->createToken('test')->plainTextToken, Conversation::factory()->create(['user_id' => $user->id])];
    }

    private function send(string $token, Conversation $conversation): TestResponse
    {
        return $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'هلا', 'request_key' => (string) Str::uuid()]);
    }

    public function test_owner_dinar_tiers_replace_the_old_ones_and_show_dollars(): void
    {
        app(DefaultPlans::class)->install();
        DB::table('exchange_rates')->insert(['rate_milli' => 12500, 'source' => 'manual', 'created_at' => now()]);
        $this->assertSame(9, app(DefaultPlans::class)->switchToDinarTiers());
        $this->assertSame(0, app(DefaultPlans::class)->switchToDinarTiers());

        $plans = $this->getJson('/api/v1/billing/plans')->assertOk()->assertJsonCount(9, 'data')->json('data');
        $this->assertSame([25000, 40000, 50000, 60000, 100000, 150000, 200000, 250000, 300000], array_column($plans, 'price_minor'));
        $this->assertSame(2.0, (float) $plans[0]['price_usd']);
        $this->assertSame(24.0, (float) $plans[8]['price_usd']);
        $this->assertFalse((bool) DB::table('plans')->where('code', 'monthly')->value('active'));
    }
}
