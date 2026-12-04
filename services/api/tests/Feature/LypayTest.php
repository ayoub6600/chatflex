<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class LypayTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const PNG = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('local');
        DB::table('plans')->insert(['code' => 'weekly', 'name_ar' => 'أسبوعية', 'name_en' => 'Weekly', 'price_minor' => 5500,
            'currency' => 'LYD', 'period_days' => 7, 'message_units' => 150, 'voice_minutes' => 15, 'active' => true,
            'created_at' => now(), 'updated_at' => now()]);
    }

    private function owner(): User
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => true])->save();

        return $user;
    }

    private function receipt(string $content = ''): UploadedFile
    {
        return UploadedFile::fake()->createWithContent('receipt.png', $content !== '' ? $content : base64_decode(self::PNG));
    }

    private function enable(): void
    {
        $this->actingAs($this->owner(), 'web');
        $this->putJson('/admin/api/console/lypay/settings', ['enabled' => true, 'bank_name' => 'مصرف الجمهورية',
            'account_name' => 'شات فليكس', 'account_number' => '123-456', 'iban' => null, 'note' => 'اكتب إيميلك في الملاحظة'])
            ->assertOk()->assertJsonPath('data.enabled', true);
        $this->app['auth']->forgetGuards();
    }

    public function test_a_transfer_is_granted_once_only_after_the_owner_approves(): void
    {
        $customer = User::factory()->create();
        $this->withToken($customer->createToken('t')->plainTextToken)
            ->getJson('/api/v1/billing/lypay')->assertOk()->assertJsonPath('data.available', false)->assertJsonPath('data.account', null);
        $this->enable();

        $this->withToken($customer->createToken('t')->plainTextToken)
            ->getJson('/api/v1/billing/lypay')->assertJsonPath('data.available', true)->assertJsonPath('data.account.account_number', '123-456');
        $reference = $this->post('/api/v1/billing/lypay', ['plan' => 'weekly', 'receipt' => $this->receipt()], ['Accept' => 'application/json'])
            ->assertCreated()->assertJsonPath('data.request.status', 'sent')->assertJsonPath('data.request.amount_minor', 5500)
            ->json('data.request.reference');
        $this->assertStringStartsWith('LP', $reference);
        $this->post('/api/v1/billing/lypay', ['plan' => 'weekly', 'receipt' => $this->receipt()], ['Accept' => 'application/json'])
            ->assertStatus(409)->assertJsonPath('code', 'open_request_exists');
        $this->assertDatabaseCount('subscriptions', 0);

        $this->app['auth']->forgetGuards();
        $this->actingAs($this->owner(), 'web');
        $id = $this->getJson('/admin/api/console/lypay')->assertOk()->assertJsonPath('pending', 1)
            ->assertJsonPath('data.0.reference', $reference)->json('data.0.id');
        $this->get("/admin/api/console/lypay/{$id}/receipt")->assertOk()->assertHeader('Content-Type', 'image/png');
        $this->postJson("/admin/api/console/lypay/{$id}/approve")->assertOk();
        $this->postJson("/admin/api/console/lypay/{$id}/approve")->assertStatus(409);
        $this->assertSame(1, DB::table('subscriptions')->where('user_id', $customer->id)->where('source', 'lypay')->count());
        $this->assertDatabaseHas('admin_audit_events', ['event' => 'billing.lypay.approved']);

        // Decided: the customer can send a new one.
        $this->app['auth']->forgetGuards();
        $this->withToken($customer->createToken('t')->plainTextToken)
            ->getJson('/api/v1/billing/lypay')->assertJsonPath('data.open_request', null)->assertJsonPath('data.last_request.status', 'approved');
    }

    public function test_rejection_needs_a_reason_and_only_images_are_accepted(): void
    {
        $this->enable();
        $customer = User::factory()->create();
        $this->withToken($customer->createToken('t')->plainTextToken);
        $this->post('/api/v1/billing/lypay', ['plan' => 'weekly', 'receipt' => UploadedFile::fake()->createWithContent('r.png', '<?php echo 1;')],
            ['Accept' => 'application/json'])->assertUnprocessable()->assertJsonPath('code', 'invalid_receipt');
        $this->post('/api/v1/billing/lypay', ['plan' => 'weekly', 'receipt' => $this->receipt()], ['Accept' => 'application/json'])->assertCreated();

        $this->app['auth']->forgetGuards();
        $this->actingAs($this->owner(), 'web');
        $id = DB::table('lypay_requests')->value('id');
        $this->postJson("/admin/api/console/lypay/{$id}/reject", ['reason' => ''])->assertUnprocessable();
        $this->postJson("/admin/api/console/lypay/{$id}/reject", ['reason' => 'ما لقيناش التحويل في الحساب'])->assertOk();
        $this->assertDatabaseCount('subscriptions', 0);

        $this->app['auth']->forgetGuards();
        $this->withToken($customer->createToken('t')->plainTextToken)
            ->getJson('/api/v1/billing/lypay')->assertJsonPath('data.last_request.reject_reason', 'ما لقيناش التحويل في الحساب');
    }

    public function test_customers_cannot_review_transfers(): void
    {
        $this->actingAs(User::factory()->create(), 'web');
        $this->getJson('/admin/api/console/lypay')->assertForbidden();
        $this->putJson('/admin/api/console/lypay/settings', ['enabled' => true])->assertForbidden();
    }
}
