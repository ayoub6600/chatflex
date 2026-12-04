<?php

namespace Tests\Feature;

use App\Domains\Notifications\ApnsClient;
use App\Domains\Notifications\PushNotifier;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class PushNotificationTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function token(string $digit = 'a'): string
    {
        return str_repeat($digit, 64);
    }

    public function test_phones_register_move_between_accounts_and_sign_out(): void
    {
        $first = User::factory()->create();
        $second = User::factory()->create();
        $this->withToken($first->createToken('t')->plainTextToken)
            ->postJson('/api/v1/devices', ['token' => strtoupper($this->token()), 'environment' => 'sandbox', 'locale' => 'en'])->assertOk();
        $this->assertDatabaseHas('push_devices', ['token' => $this->token(), 'user_id' => $first->id, 'environment' => 'sandbox', 'locale' => 'en']);

        $this->app['auth']->forgetGuards();
        $token = $second->createToken('t')->plainTextToken;
        $this->withToken($token)->postJson('/api/v1/devices', ['token' => $this->token(), 'environment' => 'production'])->assertOk();
        $this->assertDatabaseCount('push_devices', 1);
        $this->assertDatabaseHas('push_devices', ['token' => $this->token(), 'user_id' => $second->id]);

        $this->withToken($token)->postJson('/api/v1/devices', ['token' => 'not-a-token', 'environment' => 'production'])->assertUnprocessable();
        $this->withToken($token)->deleteJson('/api/v1/devices', ['token' => $this->token()])->assertNoContent();
        $this->assertDatabaseCount('push_devices', 0);
    }

    public function test_apple_gets_a_signed_request_and_dead_tokens_are_dropped(): void
    {
        $key = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_EC, 'curve_name' => 'prime256v1']);
        openssl_pkey_export($key, $pem);
        $path = tempnam(sys_get_temp_dir(), 'apns');
        file_put_contents($path, $pem);
        config(['chatflex.apns' => ['key_id' => 'KEY123', 'team_id' => 'TEAM45', 'key_path' => $path, 'bundle_id' => 'com.chatflex.chatflexCustomer']]);
        $user = User::factory()->create();
        DB::table('push_devices')->insert([
            ['user_id' => $user->id, 'token' => $this->token('a'), 'environment' => 'production', 'locale' => 'ar', 'created_at' => now(), 'updated_at' => now()],
            ['user_id' => $user->id, 'token' => $this->token('b'), 'environment' => 'sandbox', 'locale' => 'en', 'created_at' => now(), 'updated_at' => now()],
        ]);
        Http::fake([
            'api.push.apple.com/*' => Http::response('', 200),
            'api.sandbox.push.apple.com/*' => Http::response(['reason' => 'BadDeviceToken'], 400),
        ]);

        $sent = app(PushNotifier::class)->deliver($user->id, ['ar' => ['عنوان', 'نص'], 'en' => ['Title', 'Body']], ['screen' => 'wallet']);

        $this->assertSame(1, $sent);
        $this->assertDatabaseMissing('push_devices', ['token' => $this->token('b')]);
        Http::assertSent(function (ClientRequest $request) {
            if (! str_contains($request->url(), 'api.push.apple.com/3/device/'.$this->token('a'))) {
                return false;
            }
            [$head, , $signature] = explode('.', substr($request->header('authorization')[0], 7));
            $decoded = base64_decode(strtr($signature, '-_', '+/'));

            return json_decode(base64_decode($head), true) === ['alg' => 'ES256', 'kid' => 'KEY123']
                && strlen($decoded) === 64 && $request->header('apns-topic')[0] === 'com.chatflex.chatflexCustomer'
                && $request['aps']['alert']['title'] === 'عنوان' && $request['screen'] === 'wallet';
        });
        unlink($path);
    }

    public function test_plans_ending_within_a_day_are_reminded_once(): void
    {
        $recorded = new \ArrayObject;
        $this->app->instance(PushNotifier::class, new class($recorded) extends PushNotifier
        {
            public function __construct(private \ArrayObject $log)
            {
                parent::__construct(new ApnsClient);
            }

            public function notify(int $userId, array $text, array $data = []): void
            {
                $this->log[] = [$userId, $text['ar'][0]];
            }
        });
        $user = User::factory()->create();
        $plan = DB::table('plans')->insertGetId(['code' => 'weekly', 'name_ar' => 'أسبوعية', 'name_en' => 'Weekly', 'price_minor' => 5500,
            'currency' => 'LYD', 'period_days' => 7, 'message_units' => 200, 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
        $row = fn ($ends) => ['user_id' => $user->id, 'plan_id' => $plan, 'starts_at' => now()->subDays(6), 'ends_at' => $ends,
            'units_granted' => 200, 'units_remaining' => 50, 'price_minor' => 5500, 'currency' => 'LYD', 'source' => 'card',
            'created_at' => now(), 'updated_at' => now()];
        DB::table('subscriptions')->insert([$row(now()->addHours(5)), $row(now()->addDays(3))]);

        $this->artisan('plans:remind')->assertSuccessful();
        $this->artisan('plans:remind')->assertSuccessful();

        $this->assertSame([[$user->id, 'باقتك قربت تخلص ⏳']], $recorded->getArrayCopy());
    }
}
