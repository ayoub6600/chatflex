<?php

namespace Tests\Feature;

use App\Domains\Ai\Search\ImageFinder;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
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
        $this->assertSame(['text' => 'باهي', 'query' => 'Tripoli'], ImageFinder::extract("باهي\n  [[SHOW]]: Tripoli"));
        $this->assertSame(['text' => 'بلا صورة', 'query' => null], ImageFinder::extract('بلا صورة'));
    }
}
