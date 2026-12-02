<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class AdminAiSettingsTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_only_an_admin_cookie_session_can_read_or_change_provider_settings(): void
    {
        $user = User::factory()->create();
        $this->getJson('/admin/api/ai-settings')->assertUnauthorized();
        $this->withToken($user->createToken('mobile')->plainTextToken)->getJson('/admin/api/ai-settings')->assertUnauthorized();
        $this->actingAs($user, 'web')->putJson('/admin/api/ai-settings', $this->payload())->assertForbidden();
        $this->assertDatabaseHas('ai_runtime_settings', ['id' => 1, 'revision' => 1]);
    }

    public function test_readiness_and_saves_never_return_or_store_server_keys_in_the_audit(): void
    {
        $user = $this->owner();
        config(['chatflex.openrouter_free.api_key' => 'server-secret-test-key']);
        Http::preventStrayRequests();

        $this->actingAs($user, 'web')->getJson('/admin/api/ai-settings')->assertOk()
            ->assertJsonPath('data.free_key_configured', true)->assertDontSee('server-secret-test-key')
            ->assertJsonPath('data.provider', 'mock')->assertJsonPath('data.revision', 1);
        $this->putJson('/admin/api/ai-settings', $this->payload())->assertOk()->assertJsonPath('data.revision', 2);

        $audit = DB::table('admin_audit_events')->where('event', 'ai.settings.updated')->first();
        $this->assertSame($user->id, $audit->user_id);
        $this->assertStringNotContainsString('server-secret-test-key', $audit->details);
        $this->assertSame('mock', json_decode($audit->details, true)['provider_override']);
        Http::assertNothingSent();
    }

    public function test_stale_revision_returns_409_without_overwriting_the_first_save(): void
    {
        $this->actingAs($this->owner(), 'web');
        $this->putJson('/admin/api/ai-settings', $this->payload())->assertOk();
        $this->putJson('/admin/api/ai-settings', array_replace($this->payload(), ['account_daily_limit' => 3]))
            ->assertConflict()->assertJsonPath('code', 'settings_conflict');

        $this->assertDatabaseHas('ai_runtime_settings', ['revision' => 2, 'account_daily_limit' => 5]);
        $this->assertSame(1, DB::table('admin_audit_events')->where('event', 'ai.settings.updated')->count());
    }

    public function test_free_activation_requires_both_the_server_key_and_explicit_server_permission(): void
    {
        $this->actingAs($this->owner(), 'web');
        $payload = array_replace($this->payload(), ['provider' => 'openrouter_free']);
        config(['chatflex.allow_admin_live_activation' => true, 'chatflex.openrouter_free.api_key' => null]);
        $this->putJson('/admin/api/ai-settings', $payload)->assertUnprocessable()->assertJsonValidationErrors('provider');
        config(['chatflex.allow_admin_live_activation' => false, 'chatflex.openrouter_free.api_key' => 'test-key']);
        $this->putJson('/admin/api/ai-settings', $payload)->assertUnprocessable()->assertJsonValidationErrors('provider');
        config(['chatflex.allow_admin_live_activation' => true]);
        $this->putJson('/admin/api/ai-settings', $payload)->assertOk()->assertJsonPath('data.provider', 'openrouter_free');
    }

    public function test_paid_models_paid_provider_zero_limits_and_unexpected_secret_fields_are_rejected(): void
    {
        $this->actingAs($this->owner(), 'web');
        $this->putJson('/admin/api/ai-settings', array_replace($this->payload(), ['free_model' => 'openai/paid']))->assertUnprocessable()->assertJsonValidationErrors('free_model');
        $this->putJson('/admin/api/ai-settings', array_replace($this->payload(), ['provider' => 'openai']))->assertUnprocessable()->assertJsonValidationErrors('provider');
        $this->putJson('/admin/api/ai-settings', array_replace($this->payload(), ['account_daily_limit' => 0]))->assertUnprocessable()->assertJsonValidationErrors('account_daily_limit');
        $this->putJson('/admin/api/ai-settings', $this->payload() + ['api_key' => 'never-store-this'])->assertUnprocessable();
        $this->assertDatabaseHas('ai_runtime_settings', ['revision' => 1]);
    }

    public function test_settings_updates_require_csrf_even_for_an_existing_admin_session(): void
    {
        $this->actingAs($this->owner(), 'web');
        $this->app->instance('env', 'production');

        $this->putJson('https://localhost/admin/api/ai-settings', $this->payload())->assertStatus(419);

        $this->assertDatabaseHas('ai_runtime_settings', ['revision' => 1]);
    }

    public function test_trusted_admin_browser_can_preflight_a_settings_put_request(): void
    {
        config(['cors.allowed_origins' => ['https://admin.example.test']]);

        $response = $this->withHeaders(['Origin' => 'https://admin.example.test',
            'Access-Control-Request-Method' => 'PUT', 'Access-Control-Request-Headers' => 'content-type'])
            ->options('/admin/api/ai-settings')->assertSuccessful()
            ->assertHeader('Access-Control-Allow-Origin', 'https://admin.example.test')
            ->assertHeader('Access-Control-Allow-Credentials', 'true');

        $this->assertContains('PUT', array_map('trim', explode(',', $response->headers->get('Access-Control-Allow-Methods'))));
    }

    private function owner(): User
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => true])->save();

        return $user;
    }

    /** @return array<string, int|string> */
    private function payload(): array
    {
        return ['revision' => 1, 'provider' => 'mock', 'free_model' => 'openrouter/free',
            'max_output_tokens' => 512, 'platform_daily_limit' => 40, 'account_daily_limit' => 5];
    }
}
