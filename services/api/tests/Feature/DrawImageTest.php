<?php

namespace Tests\Feature;

use App\Domains\Ai\Images\ImageDrawer;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class DrawImageTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function chat(string $answer): array
    {
        config(['app.url' => 'https://chatflex.test', 'chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        Http::fake([
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => $answer]]]]),
            'image.pollinations.ai/*' => Http::response(str_repeat('j', 2048), 200, ['Content-Type' => 'image/jpeg']),
        ]);
        $user = User::factory()->create();
        $token = $user->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'رسم', 'request_key' => 'da64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');

        return [$user, $token, $id];
    }

    public function test_draw_me_sends_a_card_and_draws_the_picture_after_the_response(): void
    {
        Storage::fake('local');
        [, $token, $id] = $this->chat("تمام، بديت نرسم 🎨\n[[DRAW]] a cute orange octopus reading a book, watercolor");

        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'ارسملي أخطبوط يقرا', 'request_key' => 'fc6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15',
        ])->assertCreated()->json('data.1.content');

        $this->assertMatchesRegularExpression('#^تمام، بديت نرسم 🎨\n\n!\[🎨\]\(https://chatflex\.test/api/v1/drawings/([a-z0-9]{40})\)$#u', $content);
        preg_match('#drawings/([a-z0-9]{40})#', $content, $match);
        Http::assertSent(fn (ClientRequest $request) => str_contains($request->url(), 'image.pollinations.ai/prompt/a%20cute%20orange%20octopus'));

        $this->getJson("/api/v1/drawings/{$match[1]}/status")->assertOk()->assertJsonPath('data.status', 'ready');
        $this->get("/api/v1/drawings/{$match[1]}")->assertOk()->assertHeader('Content-Type', 'image/jpeg');
    }

    public function test_a_failed_drawing_reports_failed_and_unknown_tokens_are_missing(): void
    {
        Storage::fake('local');
        Http::fake(['image.pollinations.ai/*' => Http::response('busy', 429)]);
        $drawer = app(ImageDrawer::class);
        $token = $drawer->start('a red car');
        $this->getJson("/api/v1/drawings/{$token}/status")->assertJsonPath('data.status', 'pending');

        $drawer->draw($token);

        $this->getJson("/api/v1/drawings/{$token}/status")->assertJsonPath('data.status', 'failed');
        $this->get("/api/v1/drawings/{$token}")->assertNotFound();
        $this->getJson('/api/v1/drawings/'.str_repeat('a', 40).'/status')->assertJsonPath('data.status', 'missing');
    }

    public function test_the_daily_limit_stops_drawing(): void
    {
        Storage::fake('local');
        config(['chatflex.drawing.daily_limit' => 0]);
        [, $token, $id] = $this->chat("باهي\n[[DRAW]] a cat");

        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => 'ارسملي قطوس', 'request_key' => 'fc6d8f1e-6a51-4c55-9a51-4f1d2c3b4a16',
        ])->assertCreated()->json('data.1.content');

        $this->assertStringNotContainsString('/drawings/', $content);
        $this->assertStringContainsString('حد الرسم', $content);
        Http::assertNotSent(fn (ClientRequest $request) => str_contains($request->url(), 'pollinations'));
    }

    public function test_the_marker_line_is_always_removed(): void
    {
        $this->assertSame(['text' => 'باهي', 'prompt' => 'a cat'], ImageDrawer::extract("باهي\n [[DRAW]]: a cat"));
        $this->assertSame(['text' => 'بلا رسم', 'prompt' => null], ImageDrawer::extract('بلا رسم'));
    }
}
