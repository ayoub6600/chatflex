<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;
use ZipArchive;

class ChatDocumentTest extends TestCase
{
    use LazilyRefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        Http::fake(['openrouter.ai/*' => Http::response(['choices' => [['message' => ['content' => 'قريت الملف 👌']]]])]);
    }

    private function chat(): array
    {
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'ملف', 'request_key' => 'ea64170a-8629-4d40-9294-6153cac0687f'])->json('data.id');

        return [$token, $id];
    }

    public function test_a_word_file_is_read_and_its_text_reaches_the_model(): void
    {
        $path = tempnam(sys_get_temp_dir(), 'docx');
        $zip = new ZipArchive;
        $zip->open($path, ZipArchive::OVERWRITE);
        $zip->addFromString('[Content_Types].xml', '<Types/>');
        $zip->addFromString('word/document.xml', '<w:document><w:body><w:p><w:r><w:t>عقد إيجار محل في مصراتة</w:t></w:r></w:p></w:body></w:document>');
        $zip->close();
        [$token, $id] = $this->chat();

        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'لخصلي الملف', 'request_key' => '1d6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15',
            'document' => UploadedFile::fake()->createWithContent('عقد.docx', (string) file_get_contents($path)),
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.0.content', "لخصلي الملف\n📎 عقد.docx");
        @unlink($path);

        Http::assertSent(fn ($request) => str_contains(json_encode($request->data(), JSON_UNESCAPED_UNICODE), 'عقد إيجار محل في مصراتة'));
    }

    public function test_a_text_file_works_and_a_file_without_text_is_refused_before_anything_is_charged(): void
    {
        [$token, $id] = $this->chat();
        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن فيه؟', 'request_key' => '2d6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15',
            'document' => UploadedFile::fake()->createWithContent('list.txt', "حليب\nخبزة"),
        ], ['Accept' => 'application/json'])->assertCreated();

        $this->withToken($token)->post("/api/v1/conversations/{$id}/messages", [
            'content' => 'شن فيه؟', 'request_key' => '3d6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15',
            'document' => UploadedFile::fake()->createWithContent('x.bin', "\x00\x01\x02\x03"),
        ], ['Accept' => 'application/json'])->assertUnprocessable()->assertJsonPath('code', 'document_invalid');
        $this->assertSame(0, DB::table('conversation_requests')->where('request_key', '3d6d8f1e-6a51-4c55-9a51-4f1d2c3b4a15')->count());
    }
}
