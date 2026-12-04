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
        return UploadedFile::fake()->image('photo.png', 40, 30);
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
            && $request['messages'][array_key_last($request['messages'])]['content'][1]['type'] === 'image_url');
        Http::assertNotSent(fn ($request) => str_contains($request->url(), 'deepseek'));
    }
}
