<?php

namespace Tests\Feature;

use App\Domains\Ai\Search\ImageMaker;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class NanoLiboAndSpendTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const PNG = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

    public function test_nano_libo_draws_first_and_is_counted(): void
    {
        Storage::fake('local');
        config(['chatflex.images.nano_libo.url' => 'https://libo.example/draw', 'chatflex.images.nano_libo.key' => 'nk', 'chatflex.images.gemini' => true]);
        Http::fake(['libo.example/*' => Http::response(base64_decode(self::PNG), 200, ['Content-Type' => 'image/png'])]);
        $user = User::factory()->create();

        $this->assertNotNull(app(ImageMaker::class)->draw('bazeen on a plate', 7, [768, 768], null, $user->id, true));

        Http::assertSent(fn (ClientRequest $r) => $r->url() === 'https://libo.example/draw' && $r['seed'] === 7 && $r->hasHeader('Authorization', 'Bearer nk'));
        Http::assertSentCount(1);
        $this->assertSame('nano_libo', DB::table('image_draws')->value('provider'));
        $this->assertTrue(ImageMaker::canDrawMany());
    }

    public function test_free_pictures_never_use_nano_banana_when_libo_fails(): void
    {
        Storage::fake('local');
        config(['chatflex.images.nano_libo.url' => 'https://libo.example/draw', 'chatflex.images.gemini' => true, 'chatflex.speech.gemini.key' => 'g']);
        Http::fake([
            'libo.example/*' => Http::response('down', 503),
            'image.pollinations.ai/*' => Http::response(base64_decode(self::PNG), 200, ['Content-Type' => 'image/png']),
        ]);

        $this->assertNotNull(app(ImageMaker::class)->draw('a cat', 1));

        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), 'generateContent'));
        $this->assertSame('pollinations', DB::table('image_draws')->value('provider'));
    }

    public function test_console_shows_deepseek_wallet_and_picture_spend(): void
    {
        config(['chatflex.deepseek.api_key' => 'dk', 'chatflex.images.gemini_monthly_budget_usd' => 1]);
        Http::fake(['api.deepseek.com/user/balance' => Http::response(['is_available' => true, 'balance_infos' => [
            ['currency' => 'USD', 'total_balance' => '0.50', 'granted_balance' => '0.00', 'topped_up_balance' => '0.50'],
        ]])]);
        DB::table('image_draws')->insert(array_fill(0, 25, ['provider' => 'gemini', 'cost_usd' => 0.04, 'created_at' => now()]));
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->actingAs($owner, 'web');

        $this->getJson('/admin/api/console/spend')->assertOk()
            ->assertJsonPath('data.deepseek.balance_usd', 0.5)
            ->assertJsonPath('data.deepseek.advice', 'top_up')
            ->assertJsonPath('data.images.providers.2.provider', 'gemini')
            ->assertJsonPath('data.images.providers.2.month', 25)
            ->assertJsonPath('data.images.gemini_advice', 'near_budget');
    }
}
