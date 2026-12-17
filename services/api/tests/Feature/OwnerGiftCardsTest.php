<?php

namespace Tests\Feature;

use App\Domains\Billing\GiftCards;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

class OwnerGiftCardsTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_owner_asking_for_cards_in_chat_gets_the_choices_note(): void
    {
        $owner = $this->owner();
        $conversation = Conversation::factory()->create(['user_id' => $owner->id]);
        $content = $this->withToken($owner->createToken('mobile')->plainTextToken)
            ->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'اصنع لي 10 كروت متاع 25 دينار', 'request_key' => (string) Str::uuid()])
            ->assertCreated()->json('data.1.content');

        $this->assertMatchesRegularExpression('/\[\[CARDS:[A-Za-z0-9_-]+\]\]/', $content);
        preg_match('/\[\[CARDS:([A-Za-z0-9_-]+)\]\]/', $content, $m);
        $this->assertSame(['n' => 10, 'lyd' => 25], json_decode(base64_decode(strtr($m[1], '-_', '+/')), true));
    }

    public function test_customers_never_get_the_note_or_make_cards(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $conversation = Conversation::factory()->create(['user_id' => $user->id]);
        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", ['content' => 'اصنع لي 10 كروت', 'request_key' => (string) Str::uuid()])
            ->assertCreated()->json('data.1.content');
        $this->assertStringNotContainsString('[[CARDS', $content);
        $this->withToken($token)->getJson('/api/v1/owner/cards/options')->assertForbidden();
        $this->withToken($token)->postJson('/api/v1/owner/cards', ['plan_id' => $this->plan(), 'count' => 1, 'format' => 'image'])->assertForbidden();
    }

    public function test_prefill_reads_count_price_and_form(): void
    {
        $this->assertSame(['n' => 10, 'lyd' => 25, 'f' => 'pdf'], GiftCards::prefill('', 'دير لي ١٠ كروت ب 25 في pdf'));
        $this->assertSame(['n' => 1, 'f' => 'image'], GiftCards::prefill('', 'اصنع لي كرت واحد هدية نبعته على الواتساب'));
        $this->assertSame(['n' => 50, 'lyd' => 100, 'f' => 'xlsx'], GiftCards::prefill('50 | 100 | excel', 'كروت'));
        $this->assertSame([], GiftCards::prefill('', 'نبي كروت'));
        $this->assertFalse(GiftCards::asks('كيف حالك اليوم'));
        $this->assertStringContainsString('••••', GiftCards::extract("خذ: 1234-5678-9012-3456\n[[CARDS]] 2 | |", 'نبي كرتين'));
    }

    public function test_owner_makes_cards_in_every_form_and_a_customer_redeems_one(): void
    {
        $owner = $this->owner();
        $token = $owner->createToken('mobile')->plainTextToken;
        $planId = $this->plan();
        $this->withToken($token)->getJson('/api/v1/owner/cards/options')->assertOk()
            ->assertJsonPath('data.plans.0.id', $planId)->assertJsonPath('data.plans.0.price_lyd', 25);

        $codes = [];
        foreach (['pdf' => 'pdf', 'xlsx' => 'xlsx', 'gift' => 'pdf'] as $format => $extension) {
            $data = $this->withToken($token)->postJson('/api/v1/owner/cards', ['plan_id' => $planId, 'count' => 3, 'format' => $format, 'to' => 'محمد'])
                ->assertCreated()->assertJsonCount(3, 'data.codes')->assertJsonPath('data.plan.lyd', '25 د.ل')->json('data');
            $this->assertStringEndsWith('.'.$extension, $data['file']['url']);
            $file = $this->get(parse_url($data['file']['url'], PHP_URL_PATH))->assertOk();
            $this->assertGreaterThan(1000, strlen($file->getContent()));
            $codes = [...$codes, ...$data['codes']];
        }
        $image = $this->withToken($token)->postJson('/api/v1/owner/cards', ['plan_id' => $planId, 'count' => 1, 'format' => 'image'])
            ->assertCreated()->assertJsonPath('data.file', null)->json('data.codes.0');
        $this->assertSame(10, DB::table('recharge_cards')->where('status', 'unused')->count());
        $this->assertSame(4, DB::table('admin_audit_events')->where('event', 'billing.cards.generated')->count());

        $customer = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->withToken($customer)->postJson('/api/v1/billing/redeem', ['code' => $image])->assertCreated()
            ->assertJsonPath('data.units_remaining', 600);
        $this->withToken($customer)->postJson('/api/v1/billing/redeem', ['code' => $codes[0]])->assertCreated()
            ->assertJsonPath('data.units_remaining', 1200);
        $this->withToken($customer)->postJson('/api/v1/billing/redeem', ['code' => $image])->assertUnprocessable();
    }

    private function plan(): int
    {
        return DB::table('plans')->insertGetId(['code' => 'c25', 'name_ar' => 'باقة 25', 'name_en' => '25', 'price_minor' => 25000,
            'currency' => 'LYD', 'period_days' => 30, 'message_units' => 600, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
    }

    private function owner(): User
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => true])->save();

        return $user;
    }
}
