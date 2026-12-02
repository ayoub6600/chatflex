<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Tests\TestCase;

class AuthApiTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_registration_login_and_revocation(): void
    {
        $payload = ['name' => 'Ayoub', 'email' => 'AYOUB@example.test', 'password' => 'very-long-password', 'password_confirmation' => 'very-long-password', 'device_name' => 'iPhone'];
        $response = $this->postJson('/api/v1/auth/register', $payload)->assertCreated()->assertJsonPath('data.user.email', 'ayoub@example.test');
        $token = $response->json('data.token');
        $this->assertDatabaseMissing('personal_access_tokens', ['token' => $token]);
        $this->withToken($token)->getJson('/api/v1/auth/me')->assertOk()->assertJsonPath('data.user', null)->assertJsonPath('data.email', 'ayoub@example.test');
        $this->withToken($token)->postJson('/api/v1/auth/logout')->assertOk();
        app('auth')->forgetGuards();
        $this->withToken($token)->getJson('/api/v1/auth/me')->assertUnauthorized();
        $this->postJson('/api/v1/auth/login', ['email' => 'AYOUB@example.test', 'password' => 'very-long-password', 'device_name' => 'iPhone'])->assertOk()->assertJsonStructure(['data' => ['token']]);
    }

    public function test_invalid_password_and_duplicate_normalized_email_are_rejected(): void
    {
        User::factory()->create(['email' => 'user@example.test', 'password' => 'long-password-123']);
        $this->postJson('/api/v1/auth/login', ['email' => 'user@example.test', 'password' => 'wrong', 'device_name' => 'test'])->assertUnprocessable();
        $this->postJson('/api/v1/auth/register', ['name' => 'Test', 'email' => 'USER@example.test', 'password' => 'long-password-123', 'password_confirmation' => 'long-password-123', 'device_name' => 'test'])->assertUnprocessable()->assertJsonValidationErrors('email');
    }
}
