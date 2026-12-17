<?php

namespace Tests\Feature;

use App\Domains\Ai\Search\ImageMaker;
use App\Models\Conversation;
use App\Models\Message;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Sleep;
use Tests\TestCase;

/** The buttons under a drawn picture, the stronger model for hard pictures, and sharper pictures. */
class PictureActionsTest extends TestCase
{
    use LazilyRefreshDatabase;

    /** A 64×48 JPEG. */
    private static function jpeg(): string
    {
        return base64_decode('/9j/4AAQSkZJRgABAQEAYABgAAD//gA7Q1JFQVRPUjogZ2QtanBlZyB2MS4wICh1c2luZyBJSkcgSlBFRyB2ODApLCBxdWFsaXR5ID0gODAK/9sAQwAGBAUGBQQGBgUGBwcGCAoQCgoJCQoUDg8MEBcUGBgXFBYWGh0lHxobIxwWFiAsICMmJykqKRkfLTAtKDAlKCko/9sAQwEHBwcKCAoTCgoTKBoWGigoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgo/8AAEQgAMABAAwEiAAIRAQMRAf/EAB8AAAEFAQEBAQEBAAAAAAAAAAABAgMEBQYHCAkKC//EALUQAAIBAwMCBAMFBQQEAAABfQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEVUtHwJDNicoIJChYXGBkaJSYnKCkqNDU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6g4SFhoeIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2drh4uPk5ebn6Onq8fLz9PX29/j5+v/EAB8BAAMBAQEBAQEBAQEAAAAAAAABAgMEBQYHCAkKC//EALURAAIBAgQEAwQHBQQEAAECdwABAgMRBAUhMQYSQVEHYXETIjKBCBRCkaGxwQkjM1LwFWJy0QoWJDThJfEXGBkaJicoKSo1Njc4OTpDREVGR0hJSlNUVVZXWFlaY2RlZmdoaWpzdHV2d3h5eoKDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uLj5OXm5+jp6vLz9PX29/j5+v/aAAwDAQACEQMRAD8Ax6KKK+MP0kKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigD//Z');
    }

    /** @return array{0: string, 1: int, 2: int, 3: string} token, conversation, reply, picture name */
    private function drawn(?User $user = null): array
    {
        Storage::fake('local');
        $user ??= User::factory()->create();
        $conversation = Conversation::forceCreate(['user_id' => $user->id, 'title' => 'رسم']);
        $name = ImageMaker::keep(self::jpeg(), 'jpg');
        $reply = (new Message)->forceFill(['conversation_id' => $conversation->id, 'role' => 'assistant',
            'content' => "هذي رسمتك 🎨\n\n![صورة من ChatFlex](https://chatflex.test/api/v1/pictures/{$name})\n[[DREW:42:a red car by the sea]]"]);
        $reply->save();

        return [$user->createToken('mobile')->plainTextToken, $conversation->id, $reply->id, $name];
    }

    private function pendingJob(string $content): array
    {
        $this->assertSame(1, preg_match(ImageMaker::PENDING, $content, $match));

        return ImageMaker::decode($match[1]);
    }

    public function test_sharper_adds_a_turn_and_enlarges_the_same_picture(): void
    {
        [$token, $id, $reply, $name] = $this->drawn();
        $turn = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply}/pictures/{$name}/hd")->assertCreated()->json('data');
        $this->assertSame('✨ حسّن دقة الصورة', $turn['user']['content']);
        $job = $this->pendingJob($turn['assistant']['content']);
        $this->assertSame(['hd', $name, 'a red car by the sea'], [$job['act'], $job['src'], $job['o']]);

        // No GPU: the server enlarges it itself, twice as big, and the description is kept for later edits.
        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$turn['assistant']['id']}/draw")->assertOk()->json('data.content');
        $this->assertSame(1, preg_match('/!\[بدقة أعلى\]\(http[^)]*\/api\/v1\/pictures\/([a-z0-9]{40}\.jpg)\)/', $content, $picture));
        $size = getimagesizefromstring((string) Storage::disk('local')->get('generated/'.$picture[1]));
        $this->assertSame([128, 96], [$size[0], $size[1]]);
        $this->assertStringContainsString(':a red car by the sea]]', $content);
        $this->assertSame('local', DB::table('image_draws')->value('provider'));
    }

    public function test_sharper_uses_the_gpu_super_resolution_when_it_is_up(): void
    {
        [$token, $id, $reply, $name] = $this->drawn();
        config(['chatflex.images.nano_libo.url' => 'https://libo.example/draw', 'chatflex.images.nano_libo.key' => 'nk']);
        Http::fake(['libo.example/upscale' => Http::response(self::jpeg(), 200, ['Content-Type' => 'image/jpeg'])]);
        $turn = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply}/pictures/{$name}/hd")->json('data');
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$turn['assistant']['id']}/draw")->assertOk();
        Http::assertSent(fn (ClientRequest $r) => $r->url() === 'https://libo.example/upscale' && $r['scale'] === 2 && $r['image'] !== '');
        $this->assertSame('nano_libo', DB::table('image_draws')->value('provider'));
    }

    public function test_an_older_gpu_without_upscale_is_not_waited_for(): void
    {
        Sleep::fake();
        [$token, $id, $reply, $name] = $this->drawn();
        config(['chatflex.images.nano_libo.url' => 'https://libo.example/draw', 'chatflex.images.nano_libo.key' => 'nk']);
        Http::fake(['libo.example/upscale' => Http::response('nope', 404)]);
        $turn = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply}/pictures/{$name}/hd")->json('data');
        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$turn['assistant']['id']}/draw")->json('data.content');
        $this->assertStringContainsString('بدقة أعلى', $content);
        Http::assertSentCount(1);
        Sleep::assertNeverSlept();
    }

    public function test_cut_out_redraws_the_picture_on_white_and_more_draws_four_new_options(): void
    {
        [$token, $id, $reply, $name] = $this->drawn();
        $bg = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply}/pictures/{$name}/bg")->json('data');
        $job = $this->pendingJob($bg['assistant']['content']);
        $this->assertSame([$name, 'bg', 64, 48], [$job['src'], $job['act'], $job['w'], $job['h']]);
        $this->assertStringContainsString('pure white studio background', $job['p']);

        $more = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply}/pictures/{$name}/more")->json('data');
        $job = $this->pendingJob($more['assistant']['content']);
        $this->assertSame([4, 'a red car by the sea'], [$job['n'], $job['p']]);
        $this->assertArrayNotHasKey('src', $job);
    }

    public function test_only_my_own_picture_in_that_reply_can_be_changed(): void
    {
        [$token, $id, $reply, $name] = $this->drawn();
        $other = str_repeat('b', 40).'.jpg';
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply}/pictures/{$other}/hd")->assertStatus(422);
        $stranger = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->app['auth']->forgetGuards();
        $this->withToken($stranger)->postJson("/api/v1/conversations/{$id}/messages/{$reply}/pictures/{$name}/hd")->assertNotFound();
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply}/pictures/{$name}/rotate")->assertNotFound();
        $this->assertSame(1, Message::where('conversation_id', $id)->count());
    }

    public function test_hard_paid_pictures_go_to_the_strongest_model_first_and_easy_ones_stay_on_nano_libo(): void
    {
        Storage::fake('local');
        config(['chatflex.images.gemini' => true, 'chatflex.speech.gemini.key' => 'gk', 'chatflex.live.base_url' => 'https://gemini.example',
            'chatflex.images.nano_libo.url' => 'https://libo.example/draw', 'chatflex.images.nano_libo.key' => 'nk']);
        Http::fake([
            'gemini.example/*' => Http::response(['candidates' => [['content' => ['parts' => [['inlineData' => ['data' => base64_encode(self::jpeg())]]]]]]]),
            'libo.example/*' => Http::response(self::jpeg(), 200, ['Content-Type' => 'image/jpeg']),
        ]);
        $maker = app(ImageMaker::class);

        $this->assertNotNull($maker->draw('portrait of a Libyan grandfather smiling', 1, [1024, 1024], null, null, true));
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), 'gemini.example') && $r['generationConfig']['imageConfig']['aspectRatio'] === '1:1');
        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), 'libo.example'));

        $this->assertNotNull($maker->draw('a bowl of bazin with red sauce', 2, [1024, 1024], null, null, true));
        Http::assertSent(fn (ClientRequest $r) => str_contains($r->url(), 'libo.example') && str_contains($r['prompt'], 'sharp focus') && $r['width'] === 1024);
        // A free picture never costs money, however hard.
        $this->assertNotNull($maker->draw('portrait of a woman', 3, [1024, 1024], null, null, false));
        $this->assertSame(['gemini', 'nano_libo', 'nano_libo'], DB::table('image_draws')->orderBy('id')->pluck('provider')->all());
    }

    public function test_the_monthly_ceiling_stops_nano_banana(): void
    {
        Storage::fake('local');
        config(['chatflex.images.gemini' => true, 'chatflex.speech.gemini.key' => 'gk', 'chatflex.live.base_url' => 'https://gemini.example',
            'chatflex.images.gemini_monthly_budget_usd' => 1.0, 'chatflex.images.pollinations_key' => '']);
        DB::table('image_draws')->insert(['user_id' => null, 'provider' => 'gemini', 'cost_usd' => 1.2, 'created_at' => now()]);
        Http::fake(['image.pollinations.ai/*' => Http::response(self::jpeg(), 200, ['Content-Type' => 'image/jpeg'])]);
        $this->assertNotNull(app(ImageMaker::class)->draw('portrait of a man', 1, [1024, 1024], null, null, true));
        Http::assertNotSent(fn (ClientRequest $r) => str_contains($r->url(), 'gemini.example'));
    }

    public function test_style_words_are_not_turned_into_a_photo(): void
    {
        $this->assertStringContainsString('professional photograph', ImageMaker::polish('a camel at sunset'));
        $this->assertStringNotContainsString('photograph', ImageMaker::polish('a cartoon camel at sunset'));
        $this->assertSame('Edit this picture. x', ImageMaker::polish('Edit this picture. x'));
    }

    public function test_edit_changes_the_last_picture_itself_when_a_model_can_read_it(): void
    {
        [, $id, , $name] = $this->drawn();
        config(['chatflex.images.nano_libo.url' => 'https://libo.example/draw']);
        $reply = app(ImageMaker::class)->extract("تمام ✏️\n[[EDIT]] a red car by the sea at night", $id, fn () => null);
        $job = $this->pendingJob($reply);
        $this->assertSame([$name, 42, 'a red car by the sea at night'], [$job['src'], $job['seed'], $job['o']]);
        $this->assertStringStartsWith('Edit this picture.', $job['p']);
    }

    public function test_album_tells_drawn_pictures_ads_and_what_they_show(): void
    {
        [$token] = $this->drawn();
        $row = $this->withToken($token)->getJson('/api/v1/album')->assertOk()->json('data.0');
        $this->assertSame([true, false, 'a red car by the sea', 'هذي رسمتك 🎨'], [$row['drawn'], $row['ad'], $row['prompt'], $row['text']]);
    }
}
