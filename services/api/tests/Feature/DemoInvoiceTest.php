<?php

namespace Tests\Feature;

use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class DemoInvoiceTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_execution_debits_once_and_is_visible_in_the_history(): void
    {
        $payload = [
            'image' => UploadedFile::fake()->image('invoice.jpg'),
            'prompt' => 'اشرح الفاتورة',
            'request_key' => '6d1e1a2f-d125-4d93-91d2-abc8b21a5cd0',
        ];

        $this->postJson('/api/v1/demo/invoices', $payload)->assertOk()
            ->assertJsonPath('data.units', 2)->assertJsonPath('data.balance_after', 38);
        $this->postJson('/api/v1/demo/invoices', $payload)->assertOk()->assertJsonPath('data.balance_after', 38);
        $this->assertDatabaseHas('demo_wallets', ['id' => 1, 'balance' => 38]);
        $this->assertDatabaseCount('demo_invoice_operations', 1);
        $this->getJson('/api/v1/demo/invoices')->assertOk()->assertJsonCount(1, 'data');
    }

    public function test_request_key_cannot_be_reused_for_a_different_prompt(): void
    {
        $payload = ['image' => UploadedFile::fake()->image('invoice.jpg'), 'prompt' => 'الأول',
            'request_key' => '6d1e1a2f-d125-4d93-91d2-abc8b21a5cd1'];
        $this->postJson('/api/v1/demo/invoices', $payload)->assertOk();
        $payload['prompt'] = 'الثاني';
        $this->postJson('/api/v1/demo/invoices', $payload)->assertConflict();
        $this->assertDatabaseHas('demo_wallets', ['id' => 1, 'balance' => 38]);
    }

    public function test_insufficient_demo_balance_does_not_record_an_operation(): void
    {
        DB::table('demo_wallets')->insert(['id' => 1, 'balance' => 1, 'created_at' => now(), 'updated_at' => now()]);
        $this->postJson('/api/v1/demo/invoices', [
            'image' => UploadedFile::fake()->image('invoice.jpg'), 'prompt' => 'اشرح',
            'request_key' => '6d1e1a2f-d125-4d93-91d2-abc8b21a5cd2',
        ])->assertUnprocessable();
        $this->assertDatabaseHas('demo_wallets', ['id' => 1, 'balance' => 1]);
        $this->assertDatabaseCount('demo_invoice_operations', 0);
    }

    public function test_demo_execution_is_unavailable_in_production(): void
    {
        app()['env'] = 'production';
        $this->postJson('/api/v1/demo/invoices', [])->assertNotFound();
        $this->getJson('/api/v1/demo/invoices')->assertNotFound();
    }
}
