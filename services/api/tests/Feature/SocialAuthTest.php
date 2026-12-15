<?php

namespace Tests\Feature;

use App\Models\SocialAccount;
use App\Models\User;
use Firebase\JWT\JWT;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class SocialAuthTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const GOOGLE_WEB = 'web-client.apps.googleusercontent.com';

    private const GOOGLE_IOS = 'ios-client.apps.googleusercontent.com';

    private const APPLE_BUNDLE = 'com.chatflex.chatflexCustomer';

    private \OpenSSLAsymmetricKey $key;

    protected function setUp(): void
    {
        parent::setUp();
        config([
            'services.google.web_client_id' => self::GOOGLE_WEB,
            'services.google.ios_client_id' => self::GOOGLE_IOS,
            'services.apple.bundle_id' => self::APPLE_BUNDLE,
            'services.apple.web_service_id' => 'com.chatflex.web',
        ]);
        Cache::flush();
        $this->key = openssl_pkey_new(['private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA]);
        $rsa = openssl_pkey_get_details($this->key)['rsa'];
        $jwks = ['keys' => [[
            'kty' => 'RSA', 'alg' => 'RS256', 'use' => 'sig', 'kid' => 'test-key',
            'n' => $this->b64($rsa['n']), 'e' => $this->b64($rsa['e']),
        ]]];
        Http::fake([
            'www.googleapis.com/oauth2/v3/certs' => Http::response($jwks),
            'appleid.apple.com/auth/keys' => Http::response($jwks),
        ]);
    }

    public function test_config_reports_enabled_providers_and_public_ids_only(): void
    {
        $this->getJson('/api/v1/auth/social/config')->assertOk()
            ->assertJsonPath('data.google.enabled', true)
            ->assertJsonPath('data.google.web_client_id', self::GOOGLE_WEB)
            ->assertJsonPath('data.apple.ios_enabled', true);

        config(['services.google.web_client_id' => null, 'services.google.ios_client_id' => null]);
        $this->getJson('/api/v1/auth/social/config')->assertJsonPath('data.google.enabled', false);
        $this->postJson('/api/v1/auth/social', ['provider' => 'google', 'id_token' => 'x', 'device_name' => 'iPhone'])
            ->assertStatus(503)->assertJsonPath('code', 'provider_not_configured');
    }

    public function test_google_creates_a_verified_account_then_signs_in_again(): void
    {
        $token = $this->google(['sub' => 'g-1', 'email' => 'New@Example.test', 'name' => 'Salem']);
        $first = $this->postJson('/api/v1/auth/social', ['provider' => 'google', 'id_token' => $token, 'device_name' => 'iPhone'])
            ->assertOk()->assertJsonPath('data.user.email', 'new@example.test')->assertJsonPath('data.user.name', 'Salem');
        $this->assertNotNull($first->json('data.user.email_verified_at'));
        $this->withToken($first->json('data.token'))->getJson('/api/v1/auth/me')->assertOk();

        $this->postJson('/api/v1/auth/social', ['provider' => 'google', 'id_token' => $this->google(['sub' => 'g-1', 'email' => 'changed@example.test']), 'device_name' => 'web'])
            ->assertOk()->assertJsonPath('data.user.id', $first->json('data.user.id'));
        $this->assertSame(1, User::count());
        $this->assertSame(1, SocialAccount::count());
    }

    public function test_google_links_an_existing_verified_account_by_email_and_keeps_its_password(): void
    {
        $user = User::factory()->create(['email' => 'ayoub@example.test', 'password' => 'long-password-123']);
        $this->postJson('/api/v1/auth/social', ['provider' => 'google', 'id_token' => $this->google(['sub' => 'g-2', 'email' => 'ayoub@example.test']), 'device_name' => 'iPhone'])
            ->assertOk()->assertJsonPath('data.user.id', $user->id);
        $this->assertDatabaseHas('social_accounts', ['user_id' => $user->id, 'provider' => 'google', 'provider_user_id' => 'g-2']);
        $this->assertTrue(Hash::check('long-password-123', $user->fresh()->password));
    }

    public function test_linking_an_unverified_account_revokes_the_old_password_and_tokens(): void
    {
        $user = User::factory()->unverified()->create(['email' => 'victim@example.test', 'password' => 'attacker-password']);
        $user->createToken('attacker');
        $this->postJson('/api/v1/auth/social', ['provider' => 'google', 'id_token' => $this->google(['sub' => 'g-3', 'email' => 'victim@example.test']), 'device_name' => 'iPhone'])
            ->assertOk()->assertJsonPath('data.user.id', $user->id);
        $user->refresh();
        $this->assertNotNull($user->email_verified_at);
        $this->assertFalse(Hash::check('attacker-password', $user->password));
        $this->assertSame(1, $user->tokens()->count());
    }

    public function test_suspended_accounts_cannot_sign_in_with_a_provider(): void
    {
        User::factory()->create(['email' => 'stopped@example.test', 'suspended_at' => now()]);
        $this->postJson('/api/v1/auth/social', ['provider' => 'google', 'id_token' => $this->google(['sub' => 'g-5', 'email' => 'stopped@example.test']), 'device_name' => 'iPhone'])
            ->assertForbidden()->assertJsonPath('code', 'account_suspended');
    }

    public function test_unverified_or_missing_provider_email_cannot_create_or_join_an_account(): void
    {
        User::factory()->create(['email' => 'owner@example.test']);
        $this->postJson('/api/v1/auth/social', ['provider' => 'google', 'id_token' => $this->google(['sub' => 'g-4', 'email' => 'owner@example.test', 'email_verified' => false]), 'device_name' => 'iPhone'])
            ->assertUnprocessable()->assertJsonPath('code', 'email_required');
        $this->assertSame(0, SocialAccount::count());
    }

    public function test_tokens_with_wrong_audience_issuer_signature_or_expiry_are_rejected(): void
    {
        $bad = [
            $this->google(['aud' => 'someone-else.apps.googleusercontent.com']),
            $this->google(['iss' => 'https://evil.example']),
            $this->google(['exp' => time() - 3600]),
            JWT::encode(['iss' => 'https://accounts.google.com', 'aud' => self::GOOGLE_WEB, 'sub' => 'x', 'exp' => time() + 600], openssl_pkey_new(['private_key_bits' => 2048]), 'RS256', 'test-key'),
            'not-a-jwt',
        ];
        foreach ($bad as $token) {
            $this->postJson('/api/v1/auth/social', ['provider' => 'google', 'id_token' => $token, 'device_name' => 'iPhone'])
                ->assertUnprocessable()->assertJsonPath('code', 'invalid_social_token');
        }
        $this->assertSame(0, User::count());
    }

    public function test_apple_requires_the_matching_nonce_and_accepts_string_email_verified(): void
    {
        $nonce = str_repeat('n', 32);
        $claims = ['iss' => 'https://appleid.apple.com', 'aud' => self::APPLE_BUNDLE, 'sub' => 'a-1', 'email' => 'abc@privaterelay.appleid.com', 'email_verified' => 'true', 'nonce' => hash('sha256', $nonce)];
        $token = $this->sign($claims);

        $this->postJson('/api/v1/auth/social', ['provider' => 'apple', 'id_token' => $token, 'device_name' => 'iPhone'])->assertUnprocessable()->assertJsonValidationErrors('nonce');
        $this->postJson('/api/v1/auth/social', ['provider' => 'apple', 'id_token' => $token, 'nonce' => str_repeat('x', 32), 'device_name' => 'iPhone'])
            ->assertUnprocessable()->assertJsonPath('code', 'invalid_social_token');
        $this->postJson('/api/v1/auth/social', ['provider' => 'apple', 'id_token' => $token, 'nonce' => $nonce, 'name' => 'Ayoub', 'device_name' => 'iPhone'])
            ->assertOk()->assertJsonPath('data.user.name', 'Ayoub')->assertJsonPath('data.user.email', 'abc@privaterelay.appleid.com');

        // Apple omits the email on later sign-ins; the stored link is enough.
        unset($claims['email'], $claims['email_verified']);
        $this->postJson('/api/v1/auth/social', ['provider' => 'apple', 'id_token' => $this->sign($claims), 'nonce' => $nonce, 'device_name' => 'web'])->assertOk();
        $this->assertSame(1, User::count());
    }

    public function test_owner_console_google_sign_in_admits_only_existing_admins(): void
    {
        $customer = User::factory()->create(['email' => 'user@example.test']);
        $this->postJson('/admin/auth/google', ['id_token' => $this->google()])->assertUnprocessable();
        $this->postJson('/admin/auth/google', ['id_token' => $this->google(['email' => 'nobody@example.test', 'sub' => 'g-9'])])->assertUnprocessable();
        $this->assertSame(1, User::count());
        $this->assertSame(0, SocialAccount::count());

        $customer->forceFill(['is_admin' => true])->save();
        $this->postJson('/admin/auth/google', ['id_token' => $this->google(['email_verified' => false])])->assertUnprocessable();
        $this->postJson('/admin/auth/google', ['id_token' => $this->google(['aud' => 'someone-else'])])->assertUnprocessable();
        $this->postJson('/admin/auth/google', ['id_token' => $this->google()])->assertOk()->assertJsonPath('data.id', $customer->id);
        $this->getJson('/admin/auth/me')->assertOk();
        $this->assertDatabaseHas('social_accounts', ['user_id' => $customer->id, 'provider' => 'google', 'provider_user_id' => 'g-0']);
        $this->assertDatabaseHas('admin_audit_events', ['user_id' => $customer->id, 'event' => 'session.login_google']);

        // The linked Google account still works after the admin changes email.
        $this->postJson('/admin/auth/logout')->assertOk();
        $customer->forceFill(['email' => 'owner@example.test'])->save();
        $this->postJson('/admin/auth/google', ['id_token' => $this->google()])->assertOk();

        $customer->forceFill(['is_admin' => false])->save();
        $this->postJson('/admin/auth/google', ['id_token' => $this->google()])->assertUnprocessable();
    }

    private function google(array $claims = []): string
    {
        return $this->sign([
            'iss' => 'https://accounts.google.com', 'aud' => self::GOOGLE_WEB, 'sub' => 'g-0',
            'email' => 'user@example.test', 'email_verified' => true, ...$claims,
        ]);
    }

    private function sign(array $claims): string
    {
        return JWT::encode(['iat' => time(), 'exp' => time() + 600, ...$claims], $this->key, 'RS256', 'test-key');
    }

    private function b64(string $bytes): string
    {
        return rtrim(strtr(base64_encode($bytes), '+/', '-_'), '=');
    }
}
