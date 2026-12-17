<?php

namespace Tests\Feature;

use App\Models\Conversation;
use App\Models\User;
use Illuminate\Foundation\Testing\LazilyRefreshDatabase;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Illuminate\Testing\TestResponse;
use Tests\TestCase;

/** What the App Store and Google Play ask for: account deletion, and testers added from the owner's chat. */
class StoreReleaseTest extends TestCase
{
    use LazilyRefreshDatabase;

    public function test_customer_deletes_their_account_with_chats_files_and_sign_ins(): void
    {
        Storage::fake('local');
        [$user, $token, $chat] = $this->account();
        [$other, , $otherChat] = $this->account();
        $this->send($token, $chat, 'السلام عليكم')->assertCreated();
        $picture = str_repeat('a', 40).'.jpg';
        Storage::disk('local')->put('generated/'.$picture, 'x');
        Storage::disk('local')->put('chat-images/'.$chat->id.'/1-photo.jpg', 'x');
        Storage::disk('local')->put('chat-images/'.$otherChat->id.'/2-photo.jpg', 'x');
        $chat->messages()->create(['role' => 'assistant', 'content' => '![رسمة](https://x.test/api/v1/pictures/'.$picture.')']);

        Auth::forgetGuards();
        $this->withToken($token)->deleteJson('/api/v1/account')->assertUnprocessable();
        Auth::forgetGuards();
        $this->withToken($token)->deleteJson('/api/v1/account', ['confirm' => 'DELETE'])->assertNoContent();

        $this->assertDatabaseMissing('users', ['id' => $user->id]);
        $this->assertDatabaseMissing('conversations', ['id' => $chat->id]);
        $this->assertSame(0, DB::table('personal_access_tokens')->where('tokenable_id', $user->id)->count());
        Storage::disk('local')->assertMissing('generated/'.$picture);
        Storage::disk('local')->assertMissing('chat-images/'.$chat->id.'/1-photo.jpg');
        Storage::disk('local')->assertExists('chat-images/'.$otherChat->id.'/2-photo.jpg');
        $this->assertDatabaseHas('users', ['id' => $other->id]);

        Auth::forgetGuards();
        $this->withToken($token)->getJson('/api/v1/auth/me')->assertUnauthorized();
    }

    public function test_owner_account_is_never_deleted_from_the_app(): void
    {
        [$owner, $token] = $this->account(admin: true);

        $this->withToken($token)->deleteJson('/api/v1/account', ['confirm' => 'حذف'])->assertForbidden();
        $this->assertDatabaseHas('users', ['id' => $owner->id]);
    }

    public function test_deletion_page_is_public(): void
    {
        $this->get('/account/delete')->assertOk()->assertSee('احذف حسابي')->assertSee('Delete your ChatFlex account');
    }

    public function test_owner_adds_play_testers_from_chat_and_sees_progress(): void
    {
        config(['chatflex.play_testing.group_url' => 'https://groups.google.com/g/chatflex-testers']);
        [, $token, $chat] = $this->account(admin: true);

        $reply = $this->send($token, $chat, 'ضيف مختبر Ali@Gmail.com و sara@gmail.com')->assertCreated();
        $text = (string) $reply->json('data.1.content');
        $this->assertStringContainsString('ضفت 2 مختبر', $text);
        $this->assertStringContainsString('groups.google.com/g/chatflex-testers', $text);
        $this->assertStringContainsString('2 من 12', $text);
        $this->assertFalse($reply->json('meta.learned'));
        $this->assertDatabaseHas('play_testers', ['email' => 'ali@gmail.com']);

        $again = $this->send($token, $chat, 'زيد تستر ali@gmail.com')->assertCreated();
        $this->assertStringContainsString('مضافين من قبل', (string) $again->json('data.1.content'));
        $this->assertSame(2, DB::table('play_testers')->count());

        $list = $this->send($token, $chat, 'المختبرين؟')->assertCreated();
        $this->assertStringContainsString('sara@gmail.com', (string) $list->json('data.1.content'));
        $this->assertSame(0, DB::table('dialect_lessons')->count());
    }

    public function test_customers_cannot_add_testers(): void
    {
        [, $token, $chat] = $this->account();

        $this->send($token, $chat, 'ضيف مختبر someone@gmail.com')->assertCreated();
        $this->assertSame(0, DB::table('play_testers')->count());
    }

    private function send(string $token, Conversation $conversation, string $content): TestResponse
    {
        Auth::forgetGuards();

        return $this->withToken($token)->postJson("/api/v1/conversations/{$conversation->id}/messages", [
            'content' => $content, 'request_key' => (string) Str::uuid(),
        ]);
    }

    /** @return array{0: User, 1: string, 2: Conversation} */
    private function account(bool $admin = false): array
    {
        $user = User::factory()->create();
        $user->forceFill(['is_admin' => $admin])->save();

        return [$user, $user->createToken('mobile')->plainTextToken, Conversation::factory()->create(['user_id' => $user->id])];
    }
}
