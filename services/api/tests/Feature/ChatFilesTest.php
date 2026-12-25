<?php

namespace Tests\Feature;

use App\Domains\Ai\Search\ImageMaker;
use App\Domains\Safety\ContentSafety;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Tests\TestCase;

class ChatFilesTest extends TestCase
{
    use LazilyRefreshDatabase;

    /**
     * @param  list<string>  $answers  the assistant's replies, in order
     * @return array{0: string, 1: int, 2: array<string, mixed>}
     */
    private function ask(string $question, array $answers): array
    {
        Storage::fake('local');
        $sequence = Http::sequence();
        foreach ($answers as $text) {
            $sequence->push(['choices' => [['message' => ['content' => $text]]]]);
        }
        config(['chatflex.ai_provider' => 'openrouter_free', 'chatflex.openrouter_free.api_key' => 'or-key', 'chatflex.openrouter_free.model' => 'openrouter/free']);
        DB::table('ai_runtime_settings')->where('id', 1)->update(['provider_override' => 'openrouter_free']);
        Http::fake(['openrouter.ai/*' => $sequence]);
        $token = User::factory()->create()->createToken('mobile')->plainTextToken;
        $id = $this->withToken($token)->postJson('/api/v1/conversations', ['title' => 'x', 'request_key' => (string) Str::uuid()])->json('data.id');
        $reply = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages", [
            'content' => $question, 'request_key' => (string) Str::uuid(),
        ])->assertCreated()->json('data.1');

        return [$token, $id, $reply];
    }

    public function test_asking_for_a_pdf_makes_a_real_pdf_while_the_customer_waits(): void
    {
        [$token, $id, $reply] = $this->ask('ديرلي PDF ملخص عن نيوتن', [
            "تمام، قاعد نجهزلك الملف 📄\n[[MAKE]] pdf | ملخص نيوتن | ملخص قوانين نيوتن الثلاثة مع أمثلة",
            "```html\n<h1>قوانين نيوتن</h1><p>القانون الأول: الجسم الساكن يبقى ساكن.</p><table><tr><th>القانون</th></tr><tr><td>الأول</td></tr></table>\n```",
        ]);
        $this->assertStringStartsWith('تمام، قاعد نجهزلك الملف', $reply['content']);
        $this->assertStringNotContainsString('[[MAKE]]', $reply['content']);
        $this->assertSame(1, preg_match(ImageMaker::PENDING, $reply['content'], $pending));
        $this->assertSame('pdf', ImageMaker::decode($pending[1])['file']);

        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply['id']}/draw")->assertOk()->json('data.content');
        $this->assertStringNotContainsString('[[DRAW:', $content);
        $this->assertSame(1, preg_match('#📄 \[ملخص نيوتن\.pdf\]\((https?://[^)]+/api/v1/files/([a-z0-9]{40}\.pdf))\)#u', $content, $link));
        Http::assertSent(fn (ClientRequest $request) => ($request['max_tokens'] ?? 0) > 2048 && str_contains(json_encode($request['messages'], JSON_UNESCAPED_UNICODE), 'ديرلي PDF ملخص عن نيوتن'));

        $file = $this->get('/api/v1/files/'.$link[2])->assertOk()->assertHeader('Content-Type', 'application/pdf');
        $this->assertStringStartsWith('%PDF', $file->getContent());
        $this->get('/api/v1/files/'.str_repeat('a', 40).'.pdf')->assertNotFound();
    }

    public function test_a_simulator_is_a_sandboxed_page(): void
    {
        [$token, $id, $reply] = $this->ask('ديرلي محاكي قرض', [
            "هيا\n[[MAKE]] html | محاكي القرض | حاسبة قسط شهري",
            '<!DOCTYPE html><html lang="ar" dir="rtl"><body><input id="a"><script>document.title="x"</script></body></html>',
        ]);
        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply['id']}/draw")->json('data.content');
        $this->assertSame(1, preg_match('#🧪 \[افتح محاكي القرض\]\(https?://[^)]+/api/v1/files/([a-z0-9]{40}\.html)\)#u', $content, $link));
        $page = $this->get('/api/v1/files/'.$link[1])->assertOk();
        $this->assertStringContainsString('sandbox allow-scripts', (string) $page->headers->get('Content-Security-Policy'));
        $this->assertStringNotContainsString('allow-same-origin', (string) $page->headers->get('Content-Security-Policy'));
    }

    public function test_slides_become_powerpoint(): void
    {
        [$token, $id, $reply] = $this->ask('ديرلي باوربوينت', [
            "تمام\n[[MAKE]] powerpoint | الطاقة الشمسية | 6 شرائح",
            '{"subtitle":"ليبيا","theme":"#1E6FD9","slides":[{"title":"مقدمة","points":["نظيفة","رخيصة"]}]}',
        ]);
        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply['id']}/draw")->json('data.content');
        $this->assertSame(1, preg_match('#/api/v1/files/([a-z0-9]{40}\.pptx)\)#', $content, $link));
        $this->assertStringStartsWith('PK', Storage::disk('local')->get('generated/files/'.$link[1]));
    }

    public function test_content_that_cannot_make_a_file_says_so_instead_of_breaking(): void
    {
        [$token, $id, $reply] = $this->ask('ديرلي اكسل', ["هيا\n[[MAKE]] xlsx | مصاريف | جدول", 'ما فهمتش']);
        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply['id']}/draw")->assertOk()->json('data.content');
        $this->assertStringContainsString('ما قدرتش نجهز الملف توا', $content);
    }

    public function test_a_file_is_read_before_it_is_made(): void
    {
        [$token, $id, $reply] = $this->ask('ديرلي PDF قصة', [
            "هيا\n[[MAKE]] pdf | قصة | قصة قصيرة",
            '<h1>قصة</h1><p>قصة سكس</p>',
        ]);
        $content = $this->withToken($token)->postJson("/api/v1/conversations/{$id}/messages/{$reply['id']}/draw")->assertOk()->json('data.content');
        $this->assertStringContainsString(ContentSafety::MESSAGES['default'], $content);
        $this->assertStringNotContainsString('/api/v1/files/', $content);
        $this->assertDatabaseHas('safety_events', ['where' => 'file', 'category' => 'sexual']);
        Http::assertSent(fn (ClientRequest $request) => str_contains(json_encode($request['messages'], JSON_UNESCAPED_UNICODE), 'قصة قصيرة')
            && str_contains(json_encode($request['messages'], JSON_UNESCAPED_UNICODE), 'قواعد المحتوى (إلزامية'));
    }
}
