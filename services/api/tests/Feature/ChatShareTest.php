<?php

namespace Tests\Feature;

use App\Domains\Sharing\ChatShares;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

class ChatShareTest extends TestCase
{
    use LazilyRefreshDatabase;

    private function chatOf(User $user): Conversation
    {
        $conversation = new Conversation(['title' => 'خطة المحل']);
        $conversation->user_id = $user->id;
        $conversation->client_request_key = (string) Str::uuid();
        $conversation->save();
        $conversation->messages()->create(['role' => 'user', 'content' => 'ديرلي جدول مصاريف']);
        $conversation->messages()->create(['role' => 'assistant', 'content' => "تفضل:\n| البند | القيمة |\n|---|---|\n| إيجار | 500 |\n[[DREW:secret prompt]]\n```chart\n{\"type\":\"bar\",\"title\":\"المصاريف\",\"labels\":[\"إيجار\"],\"series\":[{\"name\":\"د.ل\",\"values\":[500]}]}\n```"]);

        return $conversation;
    }

    public function test_a_shared_chat_opens_by_link_and_a_friend_continues_their_own_copy(): void
    {
        $owner = User::factory()->create();
        $chat = $this->chatOf($owner);
        $token = $owner->createToken('mobile')->plainTextToken;

        $url = $this->withToken($token)->postJson("/api/v1/conversations/{$chat->id}/share")->assertOk()->json('data.url');
        $link = basename(parse_url($url, PHP_URL_PATH));
        // Sharing again keeps the same link.
        $this->assertSame($url, $this->withToken($token)->postJson("/api/v1/conversations/{$chat->id}/share")->json('data.url'));

        // Messages written after sharing stay private until shared again.
        $chat->messages()->create(['role' => 'user', 'content' => 'سر بعد المشاركة']);

        $this->app['auth']->forgetGuards();
        $this->getJson("/api/v1/shared/{$link}")->assertOk()->assertJsonPath('data.title', 'خطة المحل')
            ->assertJsonCount(2, 'data.messages')->assertDontSee('secret prompt')->assertDontSee('سر بعد المشاركة');

        $page = $this->get("/s/{$link}")->assertOk()->assertSee('كمّلها في شات فليكس')->assertSee('<table>', false)
            ->assertSee('class="chart"', false)->assertDontSee('secret prompt');
        $this->assertStringContainsString('/app/?share='.$link, $page->getContent());

        $friend = User::factory()->create();
        $this->app['auth']->forgetGuards();
        $friendToken = $friend->createToken('mobile')->plainTextToken;
        $copy = $this->withToken($friendToken)->postJson("/api/v1/shared/{$link}/continue")->assertOk()->json('data.id');
        $this->assertNotSame($chat->id, $copy);
        $this->assertSame(2, Conversation::find($copy)->messages()->count());
        $this->assertSame($friend->id, Conversation::find($copy)->user_id);
        // Opening the link again returns the same copy.
        $this->assertSame($copy, $this->withToken($friendToken)->postJson("/api/v1/shared/{$link}/continue")->json('data.id'));
        // The friend can't see or change the original.
        $this->withToken($friendToken)->getJson("/api/v1/conversations/{$chat->id}")->assertNotFound();
    }

    public function test_a_stopped_link_shows_nothing(): void
    {
        $owner = User::factory()->create();
        $chat = $this->chatOf($owner);
        $token = $owner->createToken('mobile')->plainTextToken;
        $link = basename(parse_url($this->withToken($token)->postJson("/api/v1/conversations/{$chat->id}/share")->json('data.url'), PHP_URL_PATH));
        $this->withToken($token)->deleteJson("/api/v1/conversations/{$chat->id}/share")->assertNoContent();

        $this->app['auth']->forgetGuards();
        $this->getJson("/api/v1/shared/{$link}")->assertNotFound();
        $this->get("/s/{$link}")->assertNotFound()->assertSee('موقّف');
    }

    public function test_only_the_owner_can_share_a_chat(): void
    {
        $chat = $this->chatOf(User::factory()->create());
        $this->app['auth']->forgetGuards();
        $stranger = User::factory()->create()->createToken('mobile')->plainTextToken;
        $this->withToken($stranger)->postJson("/api/v1/conversations/{$chat->id}/share")->assertNotFound();
    }

    public function test_shared_html_escapes_everything_but_its_own_shapes(): void
    {
        $html = ChatShares::html('<script>x</script> **مهم** [رابط](https://example.com)');
        $this->assertStringNotContainsString('<script>', $html);
        $this->assertStringContainsString('<b>مهم</b>', $html);
        $this->assertStringContainsString('href="https://example.com"', $html);
    }
}
