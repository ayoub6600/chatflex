<?php

namespace Tests\Feature;

use App\Domains\Ai\Search\ImageMaker;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class CloudflareImagesTest extends TestCase
{
    use LazilyRefreshDatabase;

    private const PNG = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

    private const TOKEN = 'cf-secret-token-123';

    private const RUN = 'https://api.cloudflare.com/client/v4/accounts/acc1/ai/run/@cf/black-forest-labs/flux-2-klein-4b';

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('local');
        config([
            'chatflex.images.cloudflare.account_id' => 'acc1',
            'chatflex.images.cloudflare.token' => self::TOKEN,
            'chatflex.images.nano_libo.url' => '',
            'chatflex.images.gemini' => false,
            'chatflex.images.pollinations_key' => '',
        ]);
    }

    /** @return array<string, mixed> */
    private static function fields(ClientRequest $request): array
    {
        return collect($request->data())->mapWithKeys(fn (array $part) => [$part['name'] => $part['contents']])->all();
    }

    private static function pollinations(): array
    {
        return ['image.pollinations.ai/*' => Http::response(base64_decode(self::PNG), 200, ['Content-Type' => 'image/png'])];
    }

    public function test_cloudflare_draws_from_a_multipart_form_and_is_counted(): void
    {
        Http::fake(['api.cloudflare.com/*' => Http::response(['result' => ['image' => self::PNG], 'success' => true])]);
        $user = User::factory()->create();

        $this->assertNotNull(app(ImageMaker::class)->draw('a bowl of bazin', 7, [1024, 1024], null, $user->id));

        Http::assertSentCount(1);
        Http::assertSent(function (ClientRequest $request) {
            $fields = self::fields($request);

            return $request->url() === self::RUN && $request->method() === 'POST' && $request->isMultipart()
                && $request->hasHeader('Authorization', 'Bearer '.self::TOKEN)
                && str_starts_with($fields['prompt'], 'a bowl of bazin') && $fields['width'] === '1024'
                && $fields['height'] === '1024' && $fields['seed'] === '7' && ! isset($fields['input_image_0']);
        });
        $draw = DB::table('image_draws')->first();
        $this->assertSame('cloudflare', $draw->provider);
        $this->assertEqualsWithDelta(0.0011, (float) $draw->cost_usd, 0.00001);
        $this->assertSame(1, ImageMaker::cloudflareToday()['today']);
        $this->assertTrue(ImageMaker::canDrawMany());
    }

    public function test_the_picture_is_also_read_from_the_top_of_the_answer(): void
    {
        Http::fake(['api.cloudflare.com/*' => Http::response(['image' => self::PNG])]);

        $this->assertNotNull(app(ImageMaker::class)->draw('a cat', 1));
        $this->assertSame('cloudflare', DB::table('image_draws')->value('provider'));
    }

    public function test_nano_libo_still_draws_before_cloudflare(): void
    {
        config(['chatflex.images.nano_libo.url' => 'https://libo.example/draw', 'chatflex.images.nano_libo.key' => 'nk']);
        Http::fake(['libo.example/*' => Http::response(base64_decode(self::PNG), 200, ['Content-Type' => 'image/png'])]);

        $this->assertNotNull(app(ImageMaker::class)->draw('a cat', 1));

        Http::assertNotSent(fn (ClientRequest $request) => str_contains($request->url(), 'cloudflare'));
        $this->assertSame('nano_libo', DB::table('image_draws')->value('provider'));
    }

    public function test_a_hard_paid_picture_goes_to_gemini_first_and_an_easy_one_to_cloudflare(): void
    {
        config(['chatflex.images.gemini' => true, 'chatflex.speech.gemini.key' => 'g']);
        Http::fake([
            'api.cloudflare.com/*' => Http::response(['result' => ['image' => self::PNG]]),
            '*generateContent' => Http::response(['candidates' => [['content' => ['parts' => [['inlineData' => ['data' => self::PNG]]]]]]]),
        ]);
        $maker = app(ImageMaker::class);

        $this->assertNotNull($maker->draw('portrait of a Libyan grandfather', 1, [1024, 1024], null, null, true));
        $this->assertNotNull($maker->draw('a bowl of bazin', 2, [1024, 1024], null, null, true));

        $this->assertSame(['gemini', 'cloudflare'], DB::table('image_draws')->orderBy('id')->pluck('provider')->all());
    }

    public function test_a_server_error_falls_to_the_next_provider_and_gives_the_place_back(): void
    {
        Http::fake(['api.cloudflare.com/*' => Http::response(['success' => false, 'errors' => [['code' => 7000]]], 500)] + self::pollinations());

        $this->assertNotNull(app(ImageMaker::class)->draw('a cat', 1));

        $this->assertSame('pollinations', DB::table('image_draws')->value('provider'));
        $this->assertSame(['today' => 0, 'daily_limit' => 90, 'stopped' => false], ImageMaker::cloudflareToday());
    }

    public function test_the_daily_limit_sends_the_rest_of_the_day_to_the_next_provider(): void
    {
        config(['chatflex.images.cloudflare.daily_limit' => 2]);
        Http::fake(['api.cloudflare.com/*' => Http::response(['result' => ['image' => self::PNG]])] + self::pollinations());
        $maker = app(ImageMaker::class);

        foreach ([1, 2, 3] as $seed) {
            $this->assertNotNull($maker->draw('a cat', $seed));
        }

        $this->assertSame(['cloudflare', 'cloudflare', 'pollinations'], DB::table('image_draws')->orderBy('id')->pluck('provider')->all());
        $this->assertSame(2, ImageMaker::cloudflareToday()['today']);

        // 00:00 UTC: a new free day.
        $this->travelTo(now('UTC')->addDay()->startOfDay()->addMinute());
        $this->assertNotNull($maker->draw('a cat', 4));
        $this->assertSame('cloudflare', DB::table('image_draws')->orderByDesc('id')->value('provider'));
    }

    public function test_a_429_stops_cloudflare_until_the_next_utc_day(): void
    {
        Http::fake(['api.cloudflare.com/*' => Http::response(['success' => false, 'errors' => [['code' => 3036, 'message' => 'daily free allocation']]], 429)] + self::pollinations());
        $maker = app(ImageMaker::class);

        $this->assertNotNull($maker->draw('a cat', 1));
        $this->assertNotNull($maker->draw('a cat', 2));

        // Asked once, then left alone for the day.
        $this->assertSame(1, Http::recorded(fn (ClientRequest $request) => str_contains($request->url(), 'cloudflare'))->count());
        $this->assertTrue(ImageMaker::cloudflareToday()['stopped']);

        $this->travelTo(now('UTC')->addDay()->startOfDay()->addMinute());
        $this->assertFalse(ImageMaker::cloudflareToday()['stopped']);
    }

    public function test_a_429_for_capacity_only_pauses_cloudflare_for_minutes(): void
    {
        Http::fake(['api.cloudflare.com/*' => Http::response(['errors' => [['code' => 3040]]], 429)] + self::pollinations());

        $this->assertNotNull(app(ImageMaker::class)->draw('a cat', 1));
        $this->assertTrue(ImageMaker::cloudflareToday()['stopped']);

        $this->travel(6)->minutes();
        $this->assertFalse(ImageMaker::cloudflareToday()['stopped']);
    }

    public function test_the_customers_photo_goes_small_as_the_reference_picture(): void
    {
        $photo = imagecreatetruecolor(1200, 800);
        ob_start();
        imagejpeg($photo);
        $source = ImageMaker::keep((string) ob_get_clean(), 'jpg');
        Http::fake(['api.cloudflare.com/*' => Http::response(['result' => ['image' => self::PNG]])]);

        $this->assertNotNull(app(ImageMaker::class)->draw('Redraw this exact person as a cartoon', 3, [1024, 1024], $source));

        Http::assertSent(function (ClientRequest $request) {
            $reference = self::fields($request)['input_image_0'] ?? null;
            $size = is_string($reference) ? getimagesizefromstring($reference) : false;

            return $size !== false && $size[0] < 512 && $size[1] < 512 && $size['mime'] === 'image/jpeg';
        });
    }

    public function test_a_refused_customer_photo_gives_nothing_instead_of_a_stranger(): void
    {
        $photo = imagecreatetruecolor(64, 64);
        ob_start();
        imagejpeg($photo);
        $source = ImageMaker::keep((string) ob_get_clean(), 'jpg');
        Http::fake(['api.cloudflare.com/*' => Http::response(['success' => false, 'errors' => [['code' => 3030, 'message' => 'flagged']]], 400)] + self::pollinations());

        $this->assertNull(app(ImageMaker::class)->draw('Redraw this exact person as a cartoon', 3, [1024, 1024], $source));

        Http::assertSentCount(1);
        $this->assertSame(0, DB::table('image_draws')->count());
        $this->assertSame(0, ImageMaker::cloudflareToday()['today']);
    }

    public function test_cloudflare_is_skipped_when_it_is_not_set_up(): void
    {
        config(['chatflex.images.cloudflare.token' => '']);
        Http::fake(self::pollinations());

        $this->assertFalse(ImageMaker::cloudflareReady());
        $this->assertFalse(ImageMaker::canDrawMany());
        $this->assertNotNull(app(ImageMaker::class)->draw('a cat', 1));

        Http::assertNotSent(fn (ClientRequest $request) => str_contains($request->url(), 'cloudflare'));
    }

    public function test_the_token_never_reaches_the_log(): void
    {
        $logged = [];
        Log::listen(function ($message) use (&$logged) {
            $logged[] = $message->message.' '.json_encode($message->context);
        });
        Http::fake(['api.cloudflare.com/*' => Http::sequence()
            ->push(['errors' => [['code' => 10000, 'message' => 'Authentication error for Bearer '.self::TOKEN]]], 401)
            ->pushFailedConnection('cURL error 28: Authorization: Bearer '.self::TOKEN)]
            + self::pollinations());
        $maker = app(ImageMaker::class);

        $maker->draw('a cat', 1);
        $maker->draw('a cat', 2);

        $this->assertCount(2, $logged);
        $this->assertStringContainsString('401', $logged[0]);
        foreach ($logged as $line) {
            $this->assertStringNotContainsString(self::TOKEN, $line);
            $this->assertStringNotContainsString('a cat', $line);
        }
        $this->assertSame(0, (int) Cache::get('cloudflare-draw:count:'.now('UTC')->format('Y-m-d')));
    }

    public function test_the_console_shows_cloudflare_and_its_free_day(): void
    {
        Http::fake(['api.cloudflare.com/*' => Http::response(['result' => ['image' => self::PNG]])]);
        app(ImageMaker::class)->draw('a cat', 1);
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $this->actingAs($owner, 'web');

        $this->getJson('/admin/api/console/spend')->assertOk()
            ->assertJsonPath('data.images.providers.1.provider', 'cloudflare')
            ->assertJsonPath('data.images.providers.1.ready', true)
            ->assertJsonPath('data.images.providers.1.today', 1)
            ->assertJsonPath('data.images.cloudflare.today', 1)
            ->assertJsonPath('data.images.cloudflare.daily_limit', 90)
            ->assertJsonPath('data.images.cloudflare.stopped', false);
    }
}
