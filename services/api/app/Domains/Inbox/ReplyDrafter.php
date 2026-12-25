<?php

namespace App\Domains\Inbox;

use App\Domains\Ai\AiRuntime;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\ProviderFactory;
use App\Domains\Safety\ContentSafety;
use App\Domains\Shop\ShopProfile;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use RuntimeException;

/**
 * Drafts one reply for a merchant to read, edit and send themselves. It never sends anything.
 * Each draft counts against the merchant's own ChatFlex daily allowance, like a chat message.
 */
final class ReplyDrafter
{
    /**
     * @param  list<array{in: bool, text: string}>  $history  oldest first
     *
     * @throws RuntimeException no_messages
     */
    public function draft(User $user, string $business, string $channel, array $history, ?string $hint): string
    {
        $messages = array_map(fn (array $m) => ['role' => $m['in'] ? 'user' : 'assistant', 'content' => $m['text']], $history);
        if ($messages === []) {
            throw new RuntimeException('no_messages');
        }
        $last = array_pop($messages);
        $runtime = app(AiRuntime::class);
        DB::transaction(fn () => $runtime->admit($user->id, (string) $runtime->snapshot()['provider']));
        $system = 'أنت تكتب مسودة رد واحدة لصاحب نشاط تجاري ('.($business ?: 'النشاط').") على زبونه في {$channel}. "
            .'اكتب بلهجة ليبية مهذبة وقصيرة، عن خدمات هذا النشاط فقط. لا تخترع أسعار أو مواعيد أو معلومات غير موجودة في المحادثة؛ '
            .'إذا ناقصك معلومة اترك مكانها بين قوسين [هكذا]. اكتب نص الرد فقط بدون شرح.'
            .($hint ? ' ملاحظة صاحب النشاط: '.mb_substr($hint, 0, 300) : '');
        $brief = app(ShopProfile::class)->brief($user->id);
        if ($brief !== '') {
            $system .= "\n\nمعلومات النشاط (استعملها للأسعار والمواعيد):\n".$brief;
        }
        $result = app(ProviderFactory::class)->single('openrouter_free', $runtime->snapshot())
            ->respond(new AiRequest(message: $last['content'], context: ['messages' => $messages, 'system' => $system.ContentSafety::INSTRUCTION]));

        return trim($result->text);
    }
}
