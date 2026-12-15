<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class ChatImageTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function png(): UploadedFile
    {
        // A real 1x1 PNG, so the test needs no GD extension.
        return UploadedFile::fake()->createWithContent('photo.png', base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=='));
    }

    public function test_a_photo_reaches_the_model_and_can_be_seen_again(): void
    {
        Storage::fake('local');
        $user = User::factory()->create();
        $token = $user->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'صورة', 'request_key' => 'ba64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');

        $data = $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن هذا؟', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2', 'image' => $this->png(),
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.0.has_image', true)->json('data');
        $this->assertStringContainsString('شفت الصورة (image/png)', $data[1]['content']);

        $this->withToken($token)->getJson("/api/v1/conversations/{$id}")->assertJsonPath('data.messages.0.has_image', true)
            ->assertJsonPath('data.messages.1.has_image', false)->assertJsonMissingPath('data.messages.0.image_path');
        $this->withToken($token)->get("/api/v1/conversations/{$id}/messages/{$data[0]['id']}/image")->assertOk()
            ->assertHeader('Content-Type', 'image/png');
        $this->withToken($token)->get("/api/v1/conversations/{$id}/messages/{$data[1]['id']}/image")->assertNotFound();

        $this->app['auth']->forgetGuards();
        $stranger = User::factory()->create()->createToken('test')->plainTextToken;
        $this->withToken($stranger)->get("/api/v1/conversations/{$id}/messages/{$data[0]['id']}/image")->assertNotFound();
    }

    public function test_only_real_pictures_are_accepted(): void
    {
        Storage::fake('local');
        $token = User::factory()->create()->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'صورة', 'request_key' => 'ba64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');
        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن هذا؟', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2',
            'image' => UploadedFile::fake()->createWithContent('photo.png', '<?php echo 1;'),
        ], ['Accept' => 'application/json'])->assertUnprocessable()->assertJsonPath('code', 'image_invalid');
        $this->assertDatabaseCount('messages', 0);
    }

    public function test_a_text_only_provider_hands_photos_to_the_free_vision_route(): void
    {
        Storage::fake('local');
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'dk', 'chatflex.openrouter_free.api_key' => 'or-key']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'deepseek']);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'هذي قطوس']]],
            'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 4]])]);
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $token = $owner->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'صورة', 'request_key' => 'ba64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');
        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن هذا؟', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2', 'image' => $this->png(),
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.1.content', 'هذي قطوس');
        Http::assertSent(fn ($request) => str_contains($request->url(), 'openrouter.ai')
            && $request['messages'][array_key_last($request['messages'])]['content'][1]['type'] === 'image_url'
            // Reasoning models must answer, not spend the whole reply thinking.
            && $request['reasoning'] === ['enabled' => false] && $request['max_tokens'] >= 2048);
        Http::assertNotSent(fn ($request) => str_contains($request->url(), 'deepseek'));
    }

    public function test_the_owner_gets_gemini_for_photos_and_free_customers_do_not(): void
    {
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'dk', 'chatflex.openrouter_free.api_key' => 'or-key',
            'chatflex.speech.gemini.key' => 'g-key']);
        Http::fake(['generativelanguage.googleapis.com/*' => Http::response(['candidates' => [['content' => ['parts' => [['text' => 'هذا كابتن أوتلوب']]]]]]),
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'قطوس']]], 'model' => 'free/vision', 'usage' => ['prompt_tokens' => 9, 'completion_tokens' => 2]])]);
        $owner = User::factory()->create(['is_admin' => true]);
        $token = $owner->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'صورة', 'request_key' => 'c2b1a9a0-1111-4d40-9294-6153cac0687f'])->json('data.id');
        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن هذا؟', 'request_key' => 'c2b1a9a0-2222-4d40-9294-6153cac0687f', 'image' => $this->png(),
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.1.content', 'هذا كابتن أوتلوب');
        Http::assertSent(fn ($request) => str_contains($request->url(), 'generativelanguage.googleapis.com')
            && isset($request['contents'][array_key_last($request['contents'])]['parts'][1]['inline_data'])
            && str_contains($request['systemInstruction']['parts'][0]['text'], 'ولا كلمة إنجليزي'));
        Http::assertNotSent(fn ($request) => str_contains($request->url(), 'openrouter.ai'));

        $customer = User::factory()->create();
        $this->app['auth']->forgetGuards();
        $token = $customer->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'صورة', 'request_key' => 'c2b1a9a0-3333-4d40-9294-6153cac0687f'])->json('data.id');
        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن هذا؟', 'request_key' => 'c2b1a9a0-4444-4d40-9294-6153cac0687f', 'image' => $this->png(),
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.1.content', 'قطوس');
    }

    public function test_a_camera_lens_guides_the_answer_and_openai_sees_it_when_the_free_route_fails(): void
    {
        Storage::fake('local');
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'dk', 'chatflex.openrouter_free.api_key' => 'or-key',
            'chatflex.openrouter_free.attempts' => 1, 'chatflex.openai.api_key' => 'oa-key', 'chatflex.openai.model' => 'gpt-test']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'deepseek']);
        Http::fake(['openrouter.ai/*' => Http::response(['error' => 'busy'], 429),
            'api.openai.com/*' => Http::response(['status' => 'completed', 'output' => [['type' => 'message', 'content' => [['type' => 'output_text', 'text' => 'المجموع 45 دينار']]]],
                'usage' => ['input_tokens' => 10, 'output_tokens' => 4]])]);
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $token = $owner->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'فاتورة', 'request_key' => 'ba64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');
        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'راجعلي الفاتورة', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2', 'image' => $this->png(), 'lens' => 'invoice',
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.1.content', 'المجموع 45 دينار');
        Http::assertSent(fn ($request) => str_contains($request->url(), 'openrouter.ai')
            && str_contains(json_encode($request['messages'], JSON_UNESCAPED_UNICODE), 'هذي فاتورة'));
        Http::assertSent(fn ($request) => str_contains($request->url(), 'api.openai.com')
            && str_contains($request['instructions'], 'صوّر وافهم') && $request['input'][array_key_last($request['input'])]['content'][1]['type'] === 'input_image');
        Http::assertNotSent(fn ($request) => str_contains($request->url(), 'deepseek'));

        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن هذا؟', 'request_key' => '24a1e9d9-71fd-4f39-9516-2f9389ed4ef2', 'image' => $this->png(), 'lens' => 'rocket',
        ], ['Accept' => 'application/json'])->assertUnprocessable();
    }
}
