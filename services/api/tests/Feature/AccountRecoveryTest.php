<?php

namespace Tests\Feature;

use App\Models\User;
use App\Notifications\AccountEmailVerification;
use App\Notifications\AccountPasswordReset;
use Illuminate\Auth\Events\Verified;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Event;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Notification;
use Illuminate\Support\Facades\Password;
use Illuminate\Support\Facades\URL;
use PHPUnit\Framework\Attributes\TestWith;
use Tests\TestCase;

class AccountRecoveryTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.account_mail.enabled' => true, 'chatflex.account_mail.app_url' => 'https://chatflex.example.test']);
    }

    public function test_reset_requests_do_not_disclose_account_existence_and_queue_localized_mail(): void
    {
        $user = User::factory()->create(['email' => 'owner@example.test']);
        Notification::fake();

        $known = $this->postJson('/api/v1/auth/forgot-password', ['email' => ' OWNER@example.test ', 'locale' => 'en'])->assertAccepted();
        $unknown = $this->postJson('/api/v1/auth/forgot-password', ['email' => 'absent@example.test', 'locale' => 'en'])->assertAccepted();

        $this->assertSame($known->json(), $unknown->json());
        $known->assertExactJson(['data' => ['status' => 'recovery_requested']])->assertHeader('Cache-Control', 'no-store, private');
        Notification::assertSentTo($user, AccountPasswordReset::class, function ($notification) use ($user): bool {
            $this->assertSame('en', $notification->locale);
            $mail = $notification->toMail($user);
            $this->assertSame('Reset your ChatFlex password', $mail->subject);
            $this->assertStringStartsWith('https://chatflex.example.test/#/reset-password?', $mail->actionUrl);
            $this->assertTrue(Hash::check($notification->token, DB::table('password_reset_tokens')->where('email', $user->email)->value('token')));

            return true;
        });
    }

    #[TestWith(['disabled'])]
    #[TestWith(['unsafe_url'])]
    #[TestWith(['log_transport'])]
    public function test_returns_503_without_creating_tokens_when_delivery_is_not_configured(string $reason): void
    {
        $user = User::factory()->create();
        Notification::fake();
        config(match ($reason) {
            'disabled' => ['chatflex.account_mail.enabled' => false],
            'unsafe_url' => ['chatflex.account_mail.app_url' => 'https://example.test/#/attacker'],
            default => ['mail.default' => 'log'],
        });

        $this->postJson('/api/v1/auth/forgot-password', ['email' => $user->email])->assertStatus(503);

        $this->assertDatabaseCount('password_reset_tokens', 0);
        Notification::assertNothingSent();
    }

    public function test_resets_password_once_and_revokes_only_the_owners_tokens_and_database_sessions(): void
    {
        $user = User::factory()->create(['password' => 'old-password-long']);
        $other = User::factory()->create();
        $user->createToken('one');
        $user->createToken('two');
        $otherToken = $other->createToken('other');
        DB::table('sessions')->insert([
            ['id' => 'owner-session', 'user_id' => $user->id, 'payload' => '', 'last_activity' => 1],
            ['id' => 'other-session', 'user_id' => $other->id, 'payload' => '', 'last_activity' => 1],
        ]);
        config(['session.driver' => 'database']);
        $token = Password::broker('users')->createToken($user);
        $payload = $this->resetPayload($user, $token) + ['is_admin' => true];

        $this->postJson('/api/v1/auth/reset-password', $payload)->assertOk()->assertJsonPath('data.status', 'password_reset');

        $this->assertTrue(Hash::check('new-password-long', $user->fresh()->password));
        $this->assertFalse($user->fresh()->is_admin);
        $this->assertSame(0, $user->tokens()->count());
        $this->assertDatabaseHas('personal_access_tokens', ['id' => $otherToken->accessToken->id]);
        $this->assertDatabaseMissing('sessions', ['id' => 'owner-session']);
        $this->assertDatabaseHas('sessions', ['id' => 'other-session']);
        $this->assertDatabaseMissing('password_reset_tokens', ['email' => $user->email]);
        $this->postJson('/api/v1/auth/reset-password', $payload)->assertUnprocessable()->assertJsonPath('code', 'invalid_recovery_link');
    }

    #[TestWith(['expired'])]
    #[TestWith(['wrong_token'])]
    #[TestWith(['different_email'])]
    #[TestWith(['mismatched_confirmation'])]
    public function test_returns_422_without_changing_the_password_for_invalid_reset_proof(string $reason): void
    {
        $this->freezeTime();
        $user = User::factory()->create(['password' => 'original-password']);
        $token = Password::broker('users')->createToken($user);
        $payload = $this->resetPayload($user, $token);
        if ($reason === 'expired') {
            $this->travel(61)->minutes();
        } elseif ($reason === 'wrong_token') {
            $payload['token'] = 'invalid';
        } elseif ($reason === 'different_email') {
            $payload['email'] = 'other@example.test';
        } else {
            $payload['password_confirmation'] = 'different-password';
        }

        $this->postJson('/api/v1/auth/reset-password', $payload)->assertUnprocessable();

        $this->assertTrue(Hash::check('original-password', $user->fresh()->password));
    }

    public function test_verification_requests_require_authentication_and_limit_mail_per_user(): void
    {
        $user = User::factory()->unverified()->create();
        Notification::fake();

        $this->postJson('/api/v1/auth/email/resend')->assertUnauthorized();
        $this->withToken($user->createToken('test')->plainTextToken)
            ->postJson('/api/v1/auth/email/resend', ['locale' => 'ar'])->assertAccepted();
        $this->postJson('/api/v1/auth/email/resend', ['locale' => 'ar'])->assertAccepted();

        Notification::assertSentToTimes($user, AccountEmailVerification::class, 1);
    }

    public function test_verification_mail_requires_an_explicit_signed_post_and_verifies_only_its_owner(): void
    {
        $this->freezeTime();
        $user = User::factory()->unverified()->create();
        $other = User::factory()->unverified()->create();
        Event::fake([Verified::class]);
        $mail = (new AccountEmailVerification)->toMail($user);
        parse_str(parse_url(parse_url($mail->actionUrl, PHP_URL_FRAGMENT), PHP_URL_QUERY), $parameters);
        $url = '/api/v1/auth/email/verify/'.$parameters['id'].'/'.$parameters['hash'].'?'.http_build_query([
            'expires' => $parameters['expires'], 'signature' => $parameters['signature'],
        ]);

        $this->getJson($url)->assertMethodNotAllowed();
        $this->assertFalse($user->fresh()->hasVerifiedEmail());
        $this->postJson($url)->assertOk()->assertJsonPath('data.status', 'email_verified');

        $this->assertTrue($user->fresh()->hasVerifiedEmail());
        $this->assertFalse($other->fresh()->hasVerifiedEmail());
        Event::assertDispatched(Verified::class, fn ($event) => $event->user->id === $user->id);
    }

    #[TestWith(['expired'])]
    #[TestWith(['tampered_owner'])]
    #[TestWith(['wrong_email_hash'])]
    public function test_returns_403_without_verifying_email_for_invalid_signed_proof(string $reason): void
    {
        $this->freezeTime();
        $user = User::factory()->unverified()->create();
        $other = User::factory()->unverified()->create();
        $url = URL::temporarySignedRoute('verification.verify', now()->addMinutes(60), [
            'id' => $user->id, 'hash' => $reason === 'wrong_email_hash' ? sha1('wrong@example.test') : sha1($user->email),
        ], absolute: false);
        if ($reason === 'expired') {
            $this->travel(61)->minutes();
        } elseif ($reason === 'tampered_owner') {
            $url = str_replace('/verify/'.$user->id.'/', '/verify/'.$other->id.'/', $url);
        }

        $this->postJson($url)->assertForbidden();

        $this->assertFalse($user->fresh()->hasVerifiedEmail());
        $this->assertFalse($other->fresh()->hasVerifiedEmail());
    }

    public function test_reset_invalidates_an_existing_admin_session_even_with_an_array_session_driver(): void
    {
        $user = User::factory()->create(['password' => 'old-password-long']);
        $user->forceFill(['is_admin' => true])->save();
        $this->postJson('/admin/auth/login', ['email' => $user->email, 'password' => 'old-password-long'])->assertOk();
        $this->getJson('/admin/auth/me')->assertOk();
        $token = Password::broker('users')->createToken($user);

        $this->postJson('/api/v1/auth/reset-password', $this->resetPayload($user, $token))->assertOk();
        Auth::forgetGuards();

        $this->getJson('/admin/auth/me')->assertUnauthorized();
    }

    public function test_queued_recovery_jobs_do_not_store_plaintext_recipient_or_token_in_the_jobs_payload(): void
    {
        config(['queue.default' => 'database']);
        $user = User::factory()->create(['email' => 'secret-recipient@example.test']);

        $this->postJson('/api/v1/auth/forgot-password', ['email' => $user->email])->assertAccepted();

        $job = DB::table('jobs')->first();
        $this->assertNotNull($job);
        $this->assertStringNotContainsString($user->email, $job->payload);
        $this->assertStringNotContainsString('new-password', $job->payload);
        $this->assertSame(1, DB::table('password_reset_tokens')->count());
    }

    public function test_returns_426_for_insecure_production_recovery_requests(): void
    {
        $this->app->instance('env', 'production');

        $this->postJson('/api/v1/auth/forgot-password', ['email' => 'test@example.test'])->assertStatus(426);
    }

    public function test_returns_429_after_five_recovery_requests_from_one_ip(): void
    {
        Notification::fake();
        for ($attempt = 0; $attempt < 5; $attempt++) {
            $this->postJson('/api/v1/auth/forgot-password', ['email' => 'absent@example.test'])->assertAccepted();
        }

        $this->postJson('/api/v1/auth/forgot-password', ['email' => 'absent@example.test'])->assertTooManyRequests();

        Notification::assertNothingSent();
    }

    /** @return array<string, string> */
    private function resetPayload(User $user, string $token): array
    {
        return ['email' => $user->email, 'token' => $token, 'password' => 'new-password-long', 'password_confirmation' => 'new-password-long'];
    }
}
