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
            // As the app sends them beside a photo: a form carries words, not true and false.
            'can_locate' => 'true', 'search' => 'false', 'tools' => 'true', 'deep' => 'false',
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

    public function test_the_free_vision_model_describes_the_photo_and_the_customers_model_answers_in_libyan(): void
    {
        Storage::fake('local');
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'dk', 'chatflex.openrouter_free.api_key' => 'or-key']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'deepseek']);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'A white cat sitting on a red carpet.']]],
            'usage' => ['prompt_tokens' => 10, 'completion_tokens' => 8]]),
            'api.deepseek.com/*' => Http::response(['choices' => [['message' => ['content' => 'هذا قطوس أبيض قاعد على زربية حمراء']]],
                'usage' => ['prompt_tokens' => 30, 'completion_tokens' => 9]])]);
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $token = $owner->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'صورة', 'request_key' => 'ba64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');
        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن هذا؟', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2', 'image' => $this->png(),
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.1.content', 'هذا قطوس أبيض قاعد على زربية حمراء');
        // The seeing model only describes the picture: no history, no system prompt.
        Http::assertSent(fn ($request) => str_contains($request->url(), 'openrouter.ai')
            && count($request['messages']) === 1
            && $request['messages'][0]['content'][1]['type'] === 'image_url'
            && str_contains($request['messages'][0]['content'][0]['text'], 'Copy every visible text exactly')
            // Reasoning models must answer, not spend the whole reply thinking.
            && $request['reasoning'] === ['enabled' => false] && $request['max_tokens'] >= 2048);
        // DeepSeek writes the reply from the description, with no picture attached.
        Http::assertSent(function ($request): bool {
            $body = (string) json_encode($request['messages'] ?? [], JSON_UNESCAPED_UNICODE);

            return str_contains($request->url(), 'deepseek') && str_contains($body, 'A white cat sitting on a red carpet.')
                && str_contains($body, 'شن هذا؟') && ! str_contains($body, 'image_url');
        });
    }

    public function test_the_owner_gets_gemini_eyes_for_photos_and_free_customers_do_not(): void
    {
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'dk', 'chatflex.openrouter_free.api_key' => 'or-key',
            'chatflex.speech.gemini.key' => 'g-key']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'deepseek']);
        Http::fake(['generativelanguage.googleapis.com/*' => Http::response(['candidates' => [['content' => ['parts' => [['text' => 'A delivery rider in an Otlop jacket.']]]]]]),
            'openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'A white cat.']]], 'usage' => ['prompt_tokens' => 9, 'completion_tokens' => 2]]),
            'api.deepseek.com/*' => Http::response(['choices' => [['message' => ['content' => 'هذا كابتن أوتلوب']]], 'usage' => ['prompt_tokens' => 30, 'completion_tokens' => 4]])]);
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $token = $owner->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'صورة', 'request_key' => 'c2b1a9a0-1111-4d40-9294-6153cac0687f'])->json('data.id');
        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن هذا؟', 'request_key' => 'c2b1a9a0-2222-4d40-9294-6153cac0687f', 'image' => $this->png(),
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.1.content', 'هذا كابتن أوتلوب');
        Http::assertSent(fn ($request) => str_contains($request->url(), 'generativelanguage.googleapis.com')
            && isset($request['contents'][array_key_last($request['contents'])]['parts'][1]['inline_data']));
        Http::assertSent(fn ($request) => str_contains($request->url(), 'deepseek')
            && str_contains((string) json_encode($request['messages'], JSON_UNESCAPED_UNICODE), 'Otlop jacket')
            && str_contains((string) json_encode($request['messages'], JSON_UNESCAPED_UNICODE), 'ولا كلمة إنجليزي'));
        Http::assertNotSent(fn ($request) => str_contains($request->url(), 'openrouter.ai'));

        $this->app['auth']->forgetGuards();
        $customer = User::factory()->create();
        $token = $customer->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'صورة', 'request_key' => 'c2b1a9a0-3333-4d40-9294-6153cac0687f'])->json('data.id');
        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن هذا؟', 'request_key' => 'c2b1a9a0-4444-4d40-9294-6153cac0687f', 'image' => $this->png(),
        ], ['Accept' => 'application/json'])->assertCreated();
        Http::assertSent(fn ($request) => str_contains($request->url(), 'openrouter.ai'));
    }

    public function test_a_camera_lens_guides_the_answer_and_openai_sees_it_when_the_free_route_fails(): void
    {
        Storage::fake('local');
        config(['chatflex.ai_provider' => 'deepseek', 'chatflex.deepseek.api_key' => 'dk', 'chatflex.openrouter_free.api_key' => 'or-key',
            'chatflex.openrouter_free.attempts' => 1, 'chatflex.openai.api_key' => 'oa-key', 'chatflex.openai.model' => 'gpt-test']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'deepseek']);
        Http::fake(['openrouter.ai/*' => Http::response(['error' => 'busy'], 429),
            'api.openai.com/*' => Http::response(['status' => 'completed', 'output' => [['type' => 'message', 'content' => [['type' => 'output_text', 'text' => 'Receipt: 3 items, total 45 LYD']]]],
                'usage' => ['input_tokens' => 10, 'output_tokens' => 4]]),
            'api.deepseek.com/*' => Http::response(['choices' => [['message' => ['content' => 'المجموع 45 دينار']]],
                'usage' => ['prompt_tokens' => 30, 'completion_tokens' => 4]])]);
        $owner = User::factory()->create();
        $owner->forceFill(['is_admin' => true])->save();
        $token = $owner->createToken('test')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'فاتورة', 'request_key' => 'ba64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');
        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'راجعلي الفاتورة', 'request_key' => '14a1e9d9-71fd-4f39-9516-2f9389ed4ef2', 'image' => $this->png(), 'lens' => 'invoice',
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.1.content', 'المجموع 45 دينار');
        Http::assertSent(fn ($request) => str_contains($request->url(), 'openrouter.ai'));
        // The free route is busy, so OpenAI describes the picture instead.
        Http::assertSent(fn ($request) => str_contains($request->url(), 'api.openai.com')
            && $request['input'][array_key_last($request['input'])]['content'][1]['type'] === 'input_image');
        // The lens guides the answer that DeepSeek writes from OpenAI's note.
        Http::assertSent(function ($request): bool {
            $body = (string) json_encode($request['messages'] ?? [], JSON_UNESCAPED_UNICODE);

            return str_contains($request->url(), 'deepseek') && str_contains($body, 'صوّر وافهم') && str_contains($body, 'هذي فاتورة')
                && str_contains($body, 'Receipt: 3 items, total 45 LYD');
        });

        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن هذا؟', 'request_key' => '24a1e9d9-71fd-4f39-9516-2f9389ed4ef2', 'image' => $this->png(), 'lens' => 'rocket',
        ], ['Accept' => 'application/json'])->assertUnprocessable();
    }
}
