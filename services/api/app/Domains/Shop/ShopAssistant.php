<?php

namespace App\Domains\Shop;

use App\Domains\Ai\AiRuntime;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\ProviderFactory;
use App\Domains\Billing\Units;
use App\Domains\Inbox\MetaPages;
use App\Domains\Notifications\PushNotifier;
use App\Domains\Safety\ContentSafety;
use App\Domains\WhatsApp\WhatsAppBusiness;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use RuntimeException;
use Throwable;

/**
 * «مساعد المحل»: answers a shop's customers on WhatsApp, Messenger and Instagram in Libyan dialect,
 * only from what the merchant taught it (info, products, prices, Q&A). It steps aside for a person
 * when it is unsure, when the customer asks for one, or as soon as the merchant replies themselves.
 * Each reply costs the merchant one ChatFlex message unit; nothing goes out without balance.
 */
final class ShopAssistant
{
    public const HANDOFF_MARKER = '[[HUMAN]]';

    /** How long the assistant stays quiet with a customer after the merchant replies by hand. */
    public const HUMAN_PAUSE_MINUTES = 120;

    /** A safety cap against loops with another bot. */
    public const MAX_REPLIES_PER_HOUR = 15;

    public const CHANNEL_LABELS = ['whatsapp' => 'واتساب', 'messenger' => 'ماسنجر', 'instagram' => 'إنستغرام'];

    public function __construct(private readonly ShopProfile $profile) {}

    /** Called from a webhook after a customer's text message was stored; answers after the HTTP reply is sent. */
    public function queue(string $channel, int $merchantId, string $customer, int $messageId): void
    {
        if (! $this->profile->autoReplyOn($merchantId) || ! $this->active($merchantId, $channel, $customer)) {
            return;
        }
        dispatch(function () use ($channel, $merchantId, $customer, $messageId) {
            try {
                $this->answer($channel, $merchantId, $customer, $messageId);
            } catch (Throwable $e) {
                report($e);
            }
        })->afterResponse();
    }

    /** @return 'sent'|'handoff'|'skipped'|'no_balance'|'failed' */
    public function answer(string $channel, int $merchantId, string $customer, int $messageId): string
    {
        $merchant = User::find($merchantId);
        if ($merchant === null || ! $this->profile->autoReplyOn($merchantId) || ! $this->active($merchantId, $channel, $customer)) {
            return 'skipped';
        }
        $history = $this->history($channel, $merchant, $customer);
        // Only the newest customer message gets an answer: a burst of messages gets one reply.
        $last = end($history);
        if ($last === false || ! $last['in'] || $last['id'] !== $messageId || $this->recentBotReplies($channel, $merchant, $customer) >= self::MAX_REPLIES_PER_HOUR) {
            return 'skipped';
        }

        $units = app(Units::class);
        try {
            $taken = DB::transaction(fn () => $units->take($merchantId, 1, 'shop_assistant'));
        } catch (RuntimeException $e) {
            if ($e->getMessage() !== 'no_balance') {
                throw $e;
            }
            $this->warnNoBalance($merchantId);

            return 'no_balance';
        }

        try {
            $reply = $this->compose($merchantId, $this->businessName($channel, $merchant), $channel, $history);
        } catch (Throwable $e) {
            $units->refund($merchantId, $taken, 'shop_assistant_failed');
            Log::warning('Shop assistant could not answer', ['channel' => $channel, 'error' => $e->getMessage()]);

            return 'failed';
        }

        try {
            $this->send($channel, $merchant, $customer, $reply['text']);
        } catch (Throwable $e) {
            $units->refund($merchantId, $taken, 'shop_assistant_failed');
            Log::warning('Shop assistant send failed', ['channel' => $channel, 'error' => $e->getMessage()]);

            return 'failed';
        }
        if ($reply['handoff']) {
            $this->contact($merchantId, $channel, $customer, ['needs_human' => true]);
            app(PushNotifier::class)->notify($merchantId, [
                'ar' => ['زبون يحتاجك', 'زبون على '.self::CHANNEL_LABELS[$channel].' يبي يحكي معاك. المساعد وقف معاه لين ترد.'],
                'en' => ['A customer needs you', 'A customer on '.ucfirst($channel).' wants to talk to you. The assistant paused for them.'],
            ], ['kind' => 'shop_handoff', 'channel' => $channel, 'customer' => $customer]);

            return 'handoff';
        }

        return 'sent';
    }

    /**
     * Writes the assistant's reply from the shop facts and the conversation.
     *
     * @param  list<array{in: bool, text: string}>  $history  oldest first, ending with the customer's message
     * @return array{text: string, handoff: bool}
     */
    public function compose(int $merchantId, string $business, string $channel, array $history): array
    {
        $messages = array_map(fn (array $m) => ['role' => $m['in'] ? 'user' : 'assistant', 'content' => $m['text']], $history);
        $last = array_pop($messages) ?? throw new RuntimeException('no_messages');
        $profile = app(AiRuntime::class)->snapshot();
        $result = app(ProviderFactory::class)->make($profile)
            ->respond(new AiRequest(message: $last['content'], context: ['messages' => $messages, 'system' => $this->instructions($merchantId, $business, $channel, count($history) <= 1).ContentSafety::INSTRUCTION]));

        return $this->parse($result->text);
    }

    /** @return array{text: string, handoff: bool} */
    public function parse(string $raw): array
    {
        $handoff = str_contains($raw, self::HANDOFF_MARKER);
        $text = trim((string) preg_replace('/\[\[[^\]]*\]\]/u', '', $raw));
        if ($text === '') {
            if (! $handoff) {
                throw new RuntimeException('empty_reply');
            }
            $text = 'تمام، بنبلّغ صاحب المحل ويرد عليك في أقرب وقت 🙏';
        }

        return ['text' => mb_substr($text, 0, 2000), 'handoff' => $handoff];
    }

    public function instructions(int $merchantId, string $business, string $channel, bool $firstMessage): string
    {
        $greeting = $firstMessage ? $this->profile->greeting($merchantId) : null;

        return 'أنت مساعد خدمة الزبائن لمحل «'.($business ?: 'المحل').'» على '.(self::CHANNEL_LABELS[$channel] ?? $channel).'. '
            .'ترد على زباين المحل بلهجة ليبية طبيعية ومهذبة، وردودك قصيرة وواضحة (جملة لثلاث جمل)، بدون رموز تنسيق. '
            .'تجاوب بس من معلومات المحل اللي تحت. ما تخترعش أسعار ولا منتجات ولا مواعيد ولا عروض ولا خصومات. '
            .'لو الزبون سأل على حاجة مش موجودة في المعلومات، أو طلب يحكي مع إنسان أو صاحب المحل، أو عنده شكوى، أو يبي يأكد طلب ويدفع، '
            .'اكتب رد قصير مهذب إنك بتبلغ صاحب المحل، وحط في آخره الرمز '.self::HANDOFF_MARKER.'. '
            .'لو الزبون سألك إنت إنسان ولا لا، قول الصدق إنك مساعد آلي للمحل. ما تحكيش في مواضيع بعيدة عن المحل. '
            .($greeting ? 'هذي أول رسالة من الزبون: ابدأ ردك بالترحيب هذا: «'.mb_substr($greeting, 0, 300).'». ' : '')
            ."\n\nمعلومات المحل:\n".$this->profile->brief($merchantId, $business);
    }

    /** The merchant typed a reply themselves: the assistant steps aside with this customer for a while. */
    public function humanReplied(int $merchantId, string $channel, string $customer): void
    {
        $this->contact($merchantId, $channel, $customer, ['needs_human' => false, 'bot_paused_until' => now()->addMinutes(self::HUMAN_PAUSE_MINUTES)]);
    }

    /** The merchant switches the assistant on or off for one customer. */
    public function setBot(int $merchantId, string $channel, string $customer, bool $on): array
    {
        $this->contact($merchantId, $channel, $customer, $on
            ? ['bot_off' => false, 'needs_human' => false, 'bot_paused_until' => null]
            : ['bot_off' => true]);

        return $this->state($merchantId, $channel, $customer);
    }

    /** @return array{bot: string, needs_human: bool} bot is on, paused, off or disabled (shop-wide switch off) */
    public function state(int $merchantId, string $channel, string $customer): array
    {
        $row = DB::table('shop_contacts')->where(['user_id' => $merchantId, 'channel' => $channel, 'customer' => $customer])->first();
        $bot = match (true) {
            ! $this->profile->autoReplyOn($merchantId) => 'disabled',
            (bool) ($row->bot_off ?? false) => 'off',
            (bool) ($row->needs_human ?? false), $row?->bot_paused_until && now()->lt($row->bot_paused_until) => 'paused',
            default => 'on',
        };

        return ['bot' => $bot, 'needs_human' => (bool) ($row->needs_human ?? false)];
    }

    /**
     * Adds bot state to inbox rows ({wa_id, ...}).
     *
     * @param  list<array<string, mixed>>  $rows
     * @return list<array<string, mixed>>
     */
    public function decorate(int $merchantId, string $channel, array $rows): array
    {
        return array_map(fn (array $row) => $row + $this->state($merchantId, $channel, (string) $row['wa_id']), $rows);
    }

    private function active(int $merchantId, string $channel, string $customer): bool
    {
        return $this->state($merchantId, $channel, $customer)['bot'] === 'on';
    }

    /** @param array<string, mixed> $values */
    private function contact(int $merchantId, string $channel, string $customer, array $values): void
    {
        $key = ['user_id' => $merchantId, 'channel' => $channel, 'customer' => $customer];
        if (DB::table('shop_contacts')->where($key)->exists()) {
            DB::table('shop_contacts')->where($key)->update($values + ['updated_at' => now()]);
        } else {
            DB::table('shop_contacts')->insert($key + $values + ['created_at' => now(), 'updated_at' => now()]);
        }
    }

    /** @return list<array{id: int, in: bool, text: string}> */
    private function history(string $channel, User $merchant, string $customer): array
    {
        $rows = $channel === 'whatsapp'
            ? app(WhatsAppBusiness::class)->messages($merchant, $customer)
            : app(MetaPages::class)->messages($merchant, $channel, $customer);

        return array_values(array_map(fn (array $m) => ['id' => (int) $m['id'], 'in' => $m['direction'] === 'in',
            'text' => $m['body'] ?? '['.$m['type'].']'], array_slice($rows, -12)));
    }

    private function recentBotReplies(string $channel, User $merchant, string $customer): int
    {
        $query = $channel === 'whatsapp'
            ? DB::table('whatsapp_messages')->whereIn('whatsapp_account_id', DB::table('whatsapp_accounts')->where('user_id', $merchant->id)->select('id'))->where('wa_id', $customer)
            : DB::table('meta_messages')->whereIn('meta_page_id', DB::table('meta_pages')->where('user_id', $merchant->id)->select('id'))->where('channel', $channel)->where('customer_id', $customer);

        return $query->where('by_bot', true)->where('created_at', '>', now()->subHour())->count();
    }

    private function send(string $channel, User $merchant, string $customer, string $text): void
    {
        if ($channel === 'whatsapp') {
            app(WhatsAppBusiness::class)->sendText($merchant, $customer, $text, true);
        } else {
            app(MetaPages::class)->sendText($merchant, $channel, $customer, $text, true);
        }
    }

    private function businessName(string $channel, User $merchant): string
    {
        $own = DB::table('shop_profiles')->where('user_id', $merchant->id)->value('name');
        if (filled($own)) {
            return (string) $own;
        }

        return (string) ($channel === 'whatsapp'
            ? DB::table('whatsapp_accounts')->where('user_id', $merchant->id)->value('name')
            : DB::table('meta_pages')->where('user_id', $merchant->id)->value('name'));
    }

    /** Tell the merchant once a day that replies stopped because their balance ran out. */
    private function warnNoBalance(int $merchantId): void
    {
        $warned = DB::table('shop_profiles')->where('user_id', $merchantId)->value('balance_warned_at');
        if ($warned !== null && now()->subDay()->lt($warned)) {
            return;
        }
        DB::table('shop_profiles')->where('user_id', $merchantId)->update(['balance_warned_at' => now()]);
        app(PushNotifier::class)->notify($merchantId, [
            'ar' => ['مساعد المحل وقف', 'رصيد رسائلك خلص، فالمساعد ما يردش على زباينك. اشحن باقة باش يرجع يرد.'],
            'en' => ['Shop assistant paused', 'Your message balance ran out, so the assistant stopped answering customers. Top up to resume.'],
        ], ['kind' => 'shop_no_balance']);
    }
}
