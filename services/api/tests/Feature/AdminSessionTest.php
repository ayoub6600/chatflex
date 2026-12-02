<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\Auth;
use Tests\TestCase;

class AdminSessionTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_only_admin_sessions_can_access_admin_endpoints(): void
    {
        $user = User::factory()->create(['password' => 'test-password-long']);
        $this->getJson('/admin/api/models')->assertUnauthorized();
        $this->withToken($user->createToken('mobile')->plainTextToken)->getJson('/admin/api/models')->assertUnauthorized();
        $this->postJson('/admin/auth/login', ['email' => $user->email, 'password' => 'test-password-long'])->assertUnprocessable();
        $this->actingAs($user, 'web')->getJson('/admin/api/models')->assertForbidden();
        Auth::forgetGuards();
        $user->forceFill(['is_admin' => true])->save();
        $this->postJson('/admin/auth/login', ['email' => $user->email, 'password' => 'test-password-long'])->assertOk()->assertJsonPath('data.id', $user->id)->assertJsonMissingPath('data.token');
        $this->getJson('/admin/api/models')->assertOk();
        $this->assertDatabaseHas('admin_audit_events', ['user_id' => $user->id, 'event' => 'session.login']);
        $this->postJson('/admin/auth/logout')->assertOk();
        Auth::forgetGuards();
        $this->getJson('/admin/auth/me')->assertUnauthorized();
    }

    public function test_registration_cannot_self_grant_admin(): void
    {
        $this->postJson('/api/v1/auth/register', [
            'name' => 'Test', 'email' => 'test@example.test', 'password' => 'test-password-long',
            'password_confirmation' => 'test-password-long', 'device_name' => 'test', 'is_admin' => true,
        ])->assertCreated();
        $this->assertFalse(User::where('email', 'test@example.test')->firstOrFail()->is_admin);
    }

    public function test_role_revocation_takes_effect_for_an_existing_session(): void
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => true])->save();
        $this->actingAs($user, 'web')->getJson('/admin/auth/me')->assertOk();
        $user->forceFill(['is_admin' => false])->save();
        $this->getJson('/admin/auth/me')->assertForbidden();
    }

    public function test_admin_login_requires_csrf_outside_the_testing_bypass(): void
    {
        $this->app->instance('env', 'production');
        $this->postJson('/admin/auth/login', ['email' => 'test@example.test', 'password' => 'anything'])->assertStatus(419);
        $this->getJson('/admin/auth/csrf')->assertStatus(426);
    }

    public function test_cors_does_not_allow_an_untrusted_origin_to_read_credentials(): void
    {
        config(['cors.allowed_origins' => ['https://admin.example.test']]);
        $this->withHeaders(['Origin' => 'https://evil.example', 'Access-Control-Request-Method' => 'GET'])
            ->options('/admin/auth/csrf')->assertHeader('Access-Control-Allow-Origin', 'https://admin.example.test');
        $this->withHeaders(['Origin' => 'https://admin.example.test', 'Access-Control-Request-Method' => 'GET'])
            ->options('/admin/auth/csrf')->assertHeader('Access-Control-Allow-Origin', 'https://admin.example.test')
            ->assertHeader('Access-Control-Allow-Credentials', 'true');
    }

    public function test_console_grant_needs_explicit_confirmation_and_creates_an_audit_record(): void
    {
        $user = User::factory()->create();
        $this->artisan('chatflex:admin', ['email' => $user->email])
            ->expectsConfirmation('Grant this account admin access?', 'no')->assertExitCode(1);
        $this->assertFalse($user->fresh()->is_admin);
        $this->artisan('chatflex:admin', ['email' => $user->email])
            ->expectsConfirmation('Grant this account admin access?', 'yes')->expectsOutput('Admin role updated.')->assertSuccessful();
        $this->assertTrue($user->fresh()->is_admin);
        $this->assertDatabaseHas('admin_audit_events', ['event' => 'role.granted.console', 'user_id' => $user->id]);
    }
}
