<?php

namespace Tests\Feature;

use App\Domains\Ai\Search\ImageFinder;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class ShowImageTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_show_me_adds_a_free_picture_under_the_reply(): void
    {
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        Http::fake([
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => "هذي لبدة، مدينة رومانية قديمة 😍\n[[SHOW]] Leptis Magna"]]]]),
            'api.openverse.org/*' => Http::response(['results' => []]),
            'commons.wikimedia.org/*' => Http::response(['query' => ['pages' => [
                ['index' => 2, 'title' => 'File:Other.svg', 'imageinfo' => [['url' => 'https://upload.wikimedia.org/o.svg', 'mime' => 'image/svg+xml']]],
                ['index' => 1, 'title' => 'File:Leptis Magna theatre.jpg', 'imageinfo' => [['thumburl' => 'https://upload.wikimedia.org/leptis.jpg', 'url' => 'https://upload.wikimedia.org/full.jpg', 'mime' => 'image/jpeg']]],
            ]]]),
        ]);
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'لبدة', 'request_key' => 'da64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');

        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'ورّيني لبدة', 'request_key' => 'fc6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15',
        ])->assertCreated()->assertJsonPath('data.1.content', "هذي لبدة، مدينة رومانية قديمة 😍\n\n![Leptis Magna theatre](https://upload.wikimedia.org/leptis.jpg)");

        Http::assertSent(fn (ClientRequest $request) => str_contains($request->url(), 'commons.wikimedia.org')
            && str_contains($request->url(), 'Leptis') && $request->hasHeader('User-Agent'));
    }

    public function test_the_marker_line_is_always_removed(): void
    {
        $this->assertSame(['text' => 'باهي', 'queries' => ['Tripoli']], ImageFinder::extract("باهي\n  [[SHOW]]: Tripoli"));
        $this->assertSame(['text' => 'بلا صورة', 'queries' => []], ImageFinder::extract('بلا صورة'));
        $this->assertSame(['text' => 'قارن', 'queries' => ['A', 'B']], ImageFinder::extract("قارن\n[[SHOW]] A\n[[SHOW]] B\n[[SHOW]] C"));
    }

    public function test_with_a_brave_key_the_picture_comes_from_the_whole_web(): void
    {
        config(['chatflex.search.brave_key' => 'brave-key']);
        Http::fake(['api.search.brave.com/*' => Http::response(['results' => [
            ['title' => 'iPhone 17 Pro <b>orange</b>', 'thumbnail' => ['src' => 'https://imgs.search.brave.com/x.jpg'], 'properties' => ['url' => 'https://shop.example/x.jpg']],
        ]])]);

        $this->assertSame(['title' => 'iPhone 17 Pro orange', 'url' => 'https://imgs.search.brave.com/x.jpg'], app(ImageFinder::class)->find('iPhone 17 Pro orange'));
        Http::assertSent(fn (ClientRequest $request) => $request->hasHeader('X-Subscription-Token', 'brave-key'));
    }

    public function test_make_me_a_picture_draws_it_while_the_app_waits(): void
    {
        Storage::fake('local');
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        $png = base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');
        Http::fake([
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => "تمام، قاعد نرسم 🎨\n[[DRAW]] a cute orange octopus [drinking] tea"]]]]),
            'image.pollinations.ai/*' => Http::response($png, 200, ['Content-Type' => 'image/png']),
        ]);
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'رسم', 'request_key' => 'da64170a-8629-4d40-9294-6153cac0687e'])->json('data.id');

        $reply = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'اصنع لي صورة أخطبوط يشرب في الشاهي', 'request_key' => 'fc6d8f1e-6a51-4c55-9a51-4f1d2c3b4a16',
        ])->assertCreated()->json('data.1');
        $this->assertStringStartsWith("تمام، قاعد نرسم 🎨\n\n[[DRAW:", $reply['content']);

        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply['id']}/draw")
            ->assertOk()->json('data.content');
        $this->assertMatchesRegularExpression('#^تمام، قاعد نرسم 🎨\n\n!\[صورة من ChatFlex\]\(http\S+/api/v1/pictures/([a-z0-9]{40}\.png)\)\n\[\[DREW:\d+:a cute orange octopus  drinking  tea\]\]$#u', $content);
        preg_match('#pictures/(\S+)\)#', $content, $match);
        $this->get('/api/v1/pictures/'.$match[1])->assertOk()->assertHeader('Content-Type', 'image/png');
        Http::assertSent(fn (ClientRequest $request) => str_contains($request->url(), 'image.pollinations.ai/prompt/a%20cute%20orange%20octopus'));

        // Drawing twice does not draw again.
        $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply['id']}/draw")->assertOk()->assertJsonPath('data.content', $content);
        Http::assertSentCount(2);
    }

    public function test_another_person_cannot_draw_in_my_chat(): void
    {
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'x', 'request_key' => 'da64170a-8629-4d40-9294-6153cac0687d'])->json('data.id');
        $other = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->withToken($other)->postJson("/api/v1/conversations/{$id}/messages/1/draw")->assertNotFound();
        $this->get('/api/v1/pictures/../../.env')->assertNotFound();
    }
}
