<?php

namespace Tests\Feature;

use App\Domains\Billing\Moamalat\MoamalatSigner;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\URL;
use Tests\TestCase;

class CardPaymentTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const FILTER = 'https://npg.moamalat.net/cube/paylink.svc/api/FilterTransactions';

    protected function setUp(): void
    {
        parent::setUp();
        config([
            'moamalat.merchant_id' => '10000001',
            'moamalat.terminal_id' => '20000002',
            'moamalat.secret_key' => str_repeat('ab', 32),
            'moamalat.token_secret' => str_repeat('c', 64),
        ]);
        Http::preventStrayRequests();
        DB::table('plans')->insert(['code' => 'monthly', 'name_ar' => 'شهرية', 'name_en' => 'Monthly', 'price_minor' => 16500,
            'currency' => 'LYD', 'period_days' => 30, 'message_units' => 600, 'voice_minutes' => 60, 'active' => true,
            'created_at' => now(), 'updated_at' => now()]);
    }

    /** @return array<string, mixed> */
    private function gatewayAnswer(string $reference, int $amount, string $status = 'Approved', string $type = 'Sale'): array
    {
        return ['Success' => true, 'Transactions' => [['DateTransactions' => [[
            'MerchantReference' => $reference, 'Status' => $status, 'TransType' => $type, 'AmountTrxn' => (string) $amount,
            'Currency' => '434', 'TransactionId' => '987654', 'TxnDateTime' => '04/12/26 20:10',
        ]]]]];
    }

    /** @return array{0: User, 1: array<string, mixed>} */
    private function startPayment(): array
    {
        $user = User::factory()->create();
        $this->withToken($user->createToken('t')->plainTextToken);
        $data = $this->postJson('/api/v1/billing/card', ['plan' => 'monthly'])->assertCreated()
            ->assertJsonPath('data.status', 'pending')->assertJsonPath('data.amount_minor', 16500)->json('data');

        return [$user, $data];
    }

    public function test_signature_is_hmac_sha256_over_sorted_fields_with_the_hex_key(): void
    {
        $expected = strtoupper(hash_hmac('sha256', 'Amount=500&MerchantId=1&TerminalId=2', hex2bin(str_repeat('ab', 32))));
        $this->assertSame($expected, MoamalatSigner::sign(['TerminalId' => '2', 'Amount' => '500', 'MerchantId' => '1']));
    }

    public function test_a_card_payment_grants_the_plan_once_only_after_the_gateway_approves(): void
    {
        [$user, $payment] = $this->startPayment();
        $this->assertStringStartsWith('CFX', $payment['reference']);
        $this->assertStringContainsString('/api/payments/moamalat/'.$payment['id'], $payment['payment_url']);

        // The hosted page signs the checkout with our ids, never the secret.
        $page = $this->get($payment['payment_url'])->assertOk()->assertHeader('Referrer-Policy', 'same-origin');
        $page->assertSee('lightbox.js', false)->assertSee('20000002', false)->assertDontSee(str_repeat('ab', 32), false);

        Http::fake([self::FILTER => Http::sequence()
            ->push(['Success' => true, 'Transactions' => []])
            ->push($this->gatewayAnswer($payment['reference'], 16500))]);
        $this->getJson('/api/v1/billing/card/'.$payment['id'])->assertOk()->assertJsonPath('data.paid', false);
        $this->assertDatabaseCount('subscriptions', 0);

        DB::table('card_payments')->update(['gateway_checked_at' => null]);
        $this->getJson('/api/v1/billing/card/'.$payment['id'])->assertOk()
            ->assertJsonPath('data.paid', true)->assertJsonPath('data.wallet.units_remaining', 600);
        DB::table('card_payments')->update(['gateway_checked_at' => null]);
        $this->getJson('/api/v1/billing/card/'.$payment['id'])->assertJsonPath('data.paid', true);
        $this->assertSame(1, DB::table('subscriptions')->where('user_id', $user->id)->where('source', 'moamalat')->count());
        Http::assertSent(fn ($request) => $request['MerchantReference'] === $payment['reference'] && $request['TerminalId'] === '20000002'
            && strlen($request['SecureHash']) === 64);
    }

    public function test_the_page_callback_alone_never_grants_and_a_wrong_amount_waits_for_review(): void
    {
        [, $payment] = $this->startPayment();
        Http::fake([self::FILTER => Http::sequence()
            ->push(['Success' => true, 'Transactions' => []])
            ->push($this->gatewayAnswer($payment['reference'], 100))]);
        $this->get($payment['payment_url'])->assertOk();
        $complete = DB::table('card_payments')->value('id');
        $url = URL::temporarySignedRoute('payments.moamalat.complete', now()->addMinutes(5), ['payment' => $complete], false);
        $this->postJson(url($url), ['Amount' => '16500', 'PayerAccount' => '4111111111111111'])->assertOk()->assertJsonPath('paid', false);
        $this->assertDatabaseCount('subscriptions', 0);
        $this->assertStringContainsString('**** 1111', (string) DB::table('card_payments')->value('callback_payload'));

        DB::table('card_payments')->update(['gateway_checked_at' => null]);
        $this->getJson('/api/v1/billing/card/'.$payment['id'])->assertJsonPath('data.status', 'needs_review');
        $this->assertDatabaseCount('subscriptions', 0);
    }

    public function test_the_reconcile_job_grants_a_payment_nobody_finished(): void
    {
        [, $payment] = $this->startPayment();
        Http::fake([self::FILTER => Http::response($this->gatewayAnswer($payment['reference'], 16500))]);
        $this->artisan('moamalat:reconcile')->assertSuccessful();
        $this->assertSame('paid', DB::table('card_payments')->value('status'));
        $this->assertDatabaseCount('subscriptions', 1);
    }

    public function test_unconfigured_or_unknown_plans_are_refused_and_others_cannot_read_a_payment(): void
    {
        [, $payment] = $this->startPayment();
        $this->postJson('/api/v1/billing/card', ['plan' => 'missing'])->assertUnprocessable();

        $this->app['auth']->forgetGuards();
        $other = User::factory()->create();
        $this->withToken($other->createToken('t')->plainTextToken)->getJson('/api/v1/billing/card/'.$payment['id'])->assertNotFound();
        $this->get('/api/payments/moamalat/'.$payment['id'])->assertForbidden();

        config(['moamalat.secret_key' => null]);
        $this->getJson('/api/v1/billing/card/options')->assertJsonPath('data.moamalat', false);
        $this->postJson('/api/v1/billing/card', ['plan' => 'monthly'])->assertUnprocessable();
    }
}
