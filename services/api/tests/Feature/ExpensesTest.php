<?php

namespace Tests\Feature;

use App\Domains\Expenses\ExpenseBook;
use App\Domains\Expenses\ReceiptReader;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Carbon;
use Tests\TestCase;

class ExpensesTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function png(): UploadedFile
    {
        // A 1×1 PNG: enough for the server's "is it really a picture" check without GD.
        return UploadedFile::fake()->createWithContent('receipt.png', base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
    }

    public function test_receipt_photo_becomes_an_expense_in_dinars(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;

        $made = $this->withToken($token)->post('/api/v1/expenses/receipt', ['photo' => $this->png()], ['Accept' => 'application/json'])
            ->assertCreated()->json('data');

        $this->assertSame('سوق الفرجاني', $made['merchant']);
        $this->assertSame(37500, $made['amount_milli']);
        $this->assertSame('food', $made['category']);
        $this->assertSame('receipt', $made['source']);
        $this->assertCount(3, $made['items']);
        $this->assertSame(now('Africa/Tripoli')->toDateString(), $made['spent_on']);

        $this->withToken($token)->post('/api/v1/expenses/receipt', ['photo' => UploadedFile::fake()->createWithContent('x.png', 'not a picture')], ['Accept' => 'application/json'])
            ->assertUnprocessable()->assertJsonPath('code', 'image_invalid');
    }

    public function test_month_totals_budget_and_left_per_day(): void
    {
        Carbon::setTestNow(Carbon::parse('2026-12-11 10:00', 'Africa/Tripoli'));
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;

        $this->withToken($token)->postJson('/api/v1/expenses', ['amount' => '٢٠٠', 'category' => 'food', 'spent_on' => '2026-12-02'])->assertCreated();
        $id = $this->withToken($token)->postJson('/api/v1/expenses', ['amount' => '50.5', 'category' => 'transport', 'merchant' => 'بنزين'])->assertCreated()->json('data.id');
        $this->withToken($token)->postJson('/api/v1/expenses', ['amount' => '100', 'category' => 'bills', 'spent_on' => '2026-11-20'])->assertCreated();
        $this->withToken($token)->postJson('/api/v1/expenses', ['amount' => 'abc', 'category' => 'food'])->assertUnprocessable();

        $month = $this->withToken($token)->putJson('/api/v1/expenses/budget', ['amount' => '600'])->assertOk()->json('data');
        $this->assertSame('2026-12', $month['month']);
        $this->assertSame(250500, $month['total_milli']);
        $this->assertSame(600000, $month['budget_milli']);
        // 349.5 left over 21 days (11th to 31st).
        $this->assertSame(16642, $month['per_day_left_milli']);
        $this->assertSame(['food', 'transport'], array_column($month['categories'], 'code'));
        $this->assertSame(80, $month['categories'][0]['percent']);
        $this->assertSame(100000, $month['previous_total_milli']);
        $this->assertSame(100000, $month['suggested_budget_milli']);
        $this->assertSame(200000, $month['days'][1]);
        // On pace for ~706 in a 600 month: watch out.
        $this->assertSame('watch', $month['status']);

        $this->withToken($token)->patchJson("/api/v1/expenses/{$id}", ['amount' => '500', 'category' => 'home'])->assertOk()->assertJsonPath('data.amount_milli', 500000);
        $this->withToken($token)->getJson('/api/v1/expenses')->assertJsonPath('data.status', 'over');

        $other = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->app['auth']->forgetGuards();
        $this->withToken($other)->patchJson("/api/v1/expenses/{$id}", ['amount' => '1'])->assertNotFound();
        $this->withToken($other)->getJson('/api/v1/expenses')->assertJsonPath('data.count', 0);

        $this->app['auth']->forgetGuards();
        $this->withToken($token)->deleteJson("/api/v1/expenses/{$id}")->assertNoContent();
        $this->withToken($token)->getJson('/api/v1/expenses?month=2026-11')->assertJsonPath('data.total_milli', 100000)->assertJsonPath('data.is_current', false);
        $this->withToken($token)->putJson('/api/v1/expenses/budget', ['amount' => ''])->assertJsonPath('data.budget_milli', null)->assertJsonPath('data.status', 'none');
        Carbon::setTestNow();
    }

    public function test_receipt_text_parsing(): void
    {
        $reader = app(ReceiptReader::class);
        $this->assertSame(1250500, ReceiptReader::money('1,250.5 د.ل'));
        $this->assertSame(37500, ReceiptReader::money('٣٧٫٥'));

        $read = $reader->parse("**MERCHANT:** Amazon\nDATE: 2001-01-01\nCURRENCY: EUR\nTOTAL: 20\nTOTAL_LYD: 260\nCATEGORY: shopping");
        $this->assertSame(260000, $read['amount_milli']);
        $this->assertSame('EUR', $read['original_currency']);
        $this->assertSame('other', $read['category']);
        // A year-old misread date falls back to today.
        $this->assertSame(now('Africa/Tripoli')->toDateString(), $read['spent_on']);

        $this->expectExceptionMessage('receipt_unreadable');
        $reader->parse("MERCHANT: -\nTOTAL: -");
    }

    public function test_status_rules(): void
    {
        $this->assertSame('none', ExpenseBook::status(10, null, null));
        $this->assertSame('ok', ExpenseBook::status(100, 1000, 500));
        $this->assertSame('watch', ExpenseBook::status(900, 1000, 950));
        $this->assertSame('over', ExpenseBook::status(1001, 1000, null));
    }
}
