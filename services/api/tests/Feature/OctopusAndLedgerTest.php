<?php

namespace Tests\Feature;

use App\Domains\Billing\Units;
use App\Domains\Billing\Wallet;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class OctopusAndLedgerTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_a_new_customer_gets_the_classic_octopus_and_can_dress_and_name_it(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $this->withToken($token)->getJson('/api/v1/octopus')->assertOk()
            ->assertJsonPath('data.name', '')->assertJsonPath('data.skin', 'orange')->assertJsonPath('data.style', 'classic')
            ->assertJsonPath('data.bubble', true)->assertJsonPath('options.hat.1', 'chechia')
            ->assertJsonPath('data.character', 'octopus')->assertJsonPath('data.tone', 'tan');

        $this->withToken($token)->putJson('/api/v1/octopus', ['name' => '  «بوبو» ', 'skin' => 'purple', 'hat' => 'chechia', 'outfit' => 'farmla'])
            ->assertOk()->assertJsonPath('data.name', 'بوبو')->assertJsonPath('data.hat', 'chechia')->assertJsonPath('data.glasses', 'none');
        // A later change keeps what was chosen before.
        $this->withToken($token)->putJson('/api/v1/octopus', ['glasses' => 'sun', 'bubble' => false])->assertOk()
            ->assertJsonPath('data.skin', 'purple')->assertJsonPath('data.glasses', 'sun')->assertJsonPath('data.bubble', false);

        // Another character instead of the octopus: a cartoon woman in a hijab.
        $this->withToken($token)->putJson('/api/v1/octopus', ['character' => 'woman', 'tone' => 'brown', 'hat' => 'hijab'])->assertOk()
            ->assertJsonPath('data.character', 'woman')->assertJsonPath('data.tone', 'brown')->assertJsonPath('data.hat', 'hijab')
            ->assertJsonPath('data.skin', 'purple');
        // Libyan characters: the haj, the grandmother in her rida, the tuareg, the bride.
        foreach (['haj', 'hajja', 'tuareg', 'bride'] as $character) {
            $this->withToken($token)->putJson('/api/v1/octopus', ['character' => $character])->assertOk()
                ->assertJsonPath('data.character', $character);
        }
        $this->withToken($token)->putJson('/api/v1/octopus', ['character' => 'dragon'])->assertUnprocessable();
        $this->withToken($token)->putJson('/api/v1/octopus', ['hat' => 'tophat'])->assertUnprocessable();
        $this->withToken($token)->putJson('/api/v1/octopus', ['name' => str_repeat('ا', 21)])->assertUnprocessable();
        $this->app['auth']->forgetGuards();
        $this->withHeaders(['Authorization' => ''])->getJson('/api/v1/octopus')->assertUnauthorized();
    }

    public function test_the_model_is_told_the_name_the_customer_gave_it(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'test-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'أهلين!']]],
            'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 4]])]);
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->withToken($token)->putJson('/api/v1/octopus', ['name' => 'زعتر', 'character' => 'cat'])->assertOk();
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'سلام', 'request_key' => fake()->uuid()])->json('data.id');

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", ['content' => 'شن اسمك؟', 'request_key' => fake()->uuid()])->assertCreated();
        Http::assertSent(fn ($request) => str_contains($request['messages'][0]['content'], 'الزبون سمّاك «زعتر»')
            && str_contains($request['messages'][0]['content'], 'شكل قطوس كرتوني'));
    }

    public function test_the_ledger_explains_where_the_messages_went(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $planId = DB::table('plans')->insertGetId(['code' => 'month', 'name_ar' => 'الشهرية', 'name_en' => 'Monthly', 'price_minor' => 1500,
            'currency' => 'LYD', 'period_days' => 30, 'message_units' => 100, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        DB::transaction(fn () => app(Wallet::class)->grant($user->id, DB::table('plans')->find($planId), 'card', 'x1', null));
        $units = app(Units::class);
        DB::transaction(fn () => $units->take($user->id, 3, 'message'));
        $taken = DB::transaction(fn () => $units->take($user->id, 2, 'shop_assistant'));
        $units->refund($user->id, $taken, 'shop_failed');
        DB::table('ledger_entries')->insert(['user_id' => $user->id, 'kind' => 'adjust', 'units' => 5, 'reason' => 'owner:secret note', 'created_at' => now()]);

        $data = $this->withToken($token)->getJson('/api/v1/billing/ledger')->assertOk()
            ->assertJsonPath('data.units_remaining', 97)->assertJsonPath('data.units_granted', 100)
            ->assertJsonPath('data.used_today', 3)->assertJsonPath('data.used_30_days', 3)
            ->assertJsonPath('data.by_kind.0', ['kind' => 'message', 'units' => 3])
            ->assertJsonCount(7, 'data.days')->assertJsonPath('data.days.6.used', 3)
            ->assertJsonPath('data.entries.0.reason', 'owner')->assertJsonPath('data.entries.0.units', 5)
            ->json('data');
        $this->assertStringNotContainsString('secret', json_encode($data, JSON_UNESCAPED_UNICODE));
        $this->assertSame('plan', collect($data['entries'])->last()['reason']);
        $this->assertSame('الشهرية', collect($data['entries'])->last()['plan_ar']);

        $this->app['auth']->forgetGuards();
        $other = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->withToken($other)->getJson('/api/v1/billing/ledger')->assertOk()->assertJsonPath('data.entries', [])->assertJsonPath('data.used_today', 0);
    }
}
