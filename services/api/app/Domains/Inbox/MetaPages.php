<?php

namespace App\Domains\Inbox;

use App\Domains\Shop\ShopAssistant;
use App\Models\User;
use Illuminate\Http\Client\PendingRequest;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use RuntimeException;
use Throwable;

/**
 * A merchant's Facebook Page and its Instagram account: Messenger and Instagram DMs in ChatFlex.
 *
 * The merchant logs in with Facebook through the ChatFlex Meta app and picks their pages in Meta's
 * own dialog; we keep each page's token encrypted and subscribe the page to our webhook. Replies go
 * out only inside Meta's free 24-hour window, and the assistant only drafts them: the merchant sends.
 */
final class MetaPages
{
    public const APP = 'meta';

    public const NAME = 'فيسبوك وإنستغرام';

    public const CHANNELS = ['messenger' => 'ماسنجر', 'instagram' => 'إنستغرام'];

    public const WINDOW_HOURS = 24;

    private const SCOPES = 'pages_show_list,pages_messaging,pages_manage_metadata,instagram_basic,instagram_manage_messages,business_management';

    public function available(): bool
    {
        return filled(config('chatflex.meta.app_id')) && filled(config('chatflex.meta.app_secret'));
    }

    /** @return array{app: string, name: string, status: string, account: ?string, channels: list<string>} */
    public function overview(User $user): array
    {
        $pages = DB::table('meta_pages')->where('user_id', $user->id)->get(['name', 'ig_username']);
        $channels = $pages->isEmpty() ? [] : array_values(array_filter(['messenger', $pages->whereNotNull('ig_username')->isNotEmpty() ? 'instagram' : null]));

        return ['app' => self::APP, 'name' => self::NAME,
            'status' => $pages->isNotEmpty() ? 'linked' : ($this->available() ? 'available' : 'soon'),
            'account' => $pages->isEmpty() ? null : $pages->pluck('name')->filter()->implode('، '),
            'channels' => $channels];
    }

    /** @return array{url: string, app_url: null} */
    public function authorizeLinks(User $user): array
    {
        $state = Crypt::encryptString(json_encode(['u' => $user->id, 'a' => self::APP, 'n' => Str::random(20), 'e' => now()->addMinutes(15)->timestamp]));

        return ['url' => 'https://www.facebook.com/'.$this->version().'/dialog/oauth?'.http_build_query([
            'client_id' => config('chatflex.meta.app_id'), 'redirect_uri' => $this->redirect(),
            'state' => $state, 'scope' => self::SCOPES, 'response_type' => 'code',
        ]), 'app_url' => null];
    }

    /** Facebook sent the browser back: keep the pages the merchant granted and subscribe them. */
    public function complete(string $code, string $state): int
    {
        try {
            $data = json_decode(Crypt::decryptString($state), true, flags: JSON_THROW_ON_ERROR);
        } catch (Throwable) {
            throw new RuntimeException('bad_state');
        }
        if (($data['a'] ?? null) !== self::APP || ($data['e'] ?? 0) < now()->timestamp || ! is_int($data['u'] ?? null)) {
            throw new RuntimeException('bad_state');
        }
        $short = Http::timeout(20)->get($this->graph('oauth/access_token'), [
            'client_id' => config('chatflex.meta.app_id'), 'client_secret' => config('chatflex.meta.app_secret'),
            'redirect_uri' => $this->redirect(), 'code' => $code,
        ])->json('access_token');
        // A long-lived user token gives page tokens that do not expire.
        $long = is_string($short) ? Http::timeout(20)->get($this->graph('oauth/access_token'), [
            'grant_type' => 'fb_exchange_token', 'client_id' => config('chatflex.meta.app_id'),
            'client_secret' => config('chatflex.meta.app_secret'), 'fb_exchange_token' => $short,
        ])->json('access_token') : null;
        if (! is_string($long)) {
            throw new RuntimeException('token_failed');
        }
        $pages = Http::timeout(20)->get($this->graph('me/accounts'), [
            'access_token' => $long, 'fields' => 'id,name,access_token,instagram_business_account{id,username}', 'limit' => 25,
        ])->json('data');
        if (! is_array($pages) || $pages === []) {
            throw new RuntimeException('no_pages');
        }
        foreach ($pages as $page) {
            if (! is_string($page['id'] ?? null) || ! is_string($page['access_token'] ?? null)) {
                continue;
            }
            $subscribed = Http::timeout(20)->post($this->graph("{$page['id']}/subscribed_apps"), [
                'subscribed_fields' => 'messages', 'access_token' => $page['access_token'],
            ]);
            if ($subscribed->failed()) {
                Log::warning('Meta page subscribe refused', ['status' => $subscribed->status(), 'code' => $subscribed->json('error.code')]);
            }
            $ig = $page['instagram_business_account'] ?? null;
            DB::table('meta_pages')->updateOrInsert(['page_id' => $page['id']], [
                'user_id' => $data['u'], 'name' => mb_substr((string) ($page['name'] ?? ''), 0, 190) ?: null,
                'ig_id' => is_array($ig) ? ($ig['id'] ?? null) : null,
                'ig_username' => is_array($ig) ? ($ig['username'] ?? null) : null,
                'access_token' => Crypt::encryptString($page['access_token']),
                'created_at' => now(), 'updated_at' => now(),
            ]);
        }

        return $data['u'];
    }

    public function unlink(User $user): void
    {
        foreach (DB::table('meta_pages')->where('user_id', $user->id)->get() as $page) {
            try {
                Http::timeout(10)->delete($this->graph("{$page->page_id}/subscribed_apps"), ['access_token' => Crypt::decryptString($page->access_token)]);
            } catch (Throwable) {
            }
        }
        DB::table('meta_pages')->where('user_id', $user->id)->delete();
    }

    public function validSignature(string $body, ?string $header): bool
    {
        $secret = (string) config('chatflex.meta.app_secret');

        return $secret !== '' && is_string($header) && hash_equals('sha256='.hash_hmac('sha256', $body, $secret), $header);
    }

    /** Messenger (`object: page`) and Instagram (`object: instagram`) webhooks: customers' messages. */
    public function receive(array $payload): void
    {
        $channel = match ($payload['object'] ?? null) {
            'page' => 'messenger', 'instagram' => 'instagram', default => null,
        };
        if ($channel === null) {
            return;
        }
        foreach ((array) ($payload['entry'] ?? []) as $entry) {
            $page = DB::table('meta_pages')->where($channel === 'messenger' ? 'page_id' : 'ig_id', (string) ($entry['id'] ?? ''))->first();
            if ($page === null) {
                continue;
            }
            foreach ((array) ($entry['messaging'] ?? []) as $event) {
                $message = $event['message'] ?? null;
                $from = (string) ($event['sender']['id'] ?? '');
                if (! is_array($message) || ($message['is_echo'] ?? false) || $from === '' || ! is_string($message['mid'] ?? null)) {
                    continue;
                }
                $attachment = $message['attachments'][0]['type'] ?? null;
                $stored = DB::table('meta_messages')->insertOrIgnore([
                    'meta_page_id' => $page->id, 'channel' => $channel, 'customer_id' => mb_substr($from, 0, 64),
                    'contact_name' => $this->nameFor($page, $channel, $from), 'direction' => 'in',
                    'type' => isset($message['text']) ? 'text' : (is_string($attachment) ? mb_substr($attachment, 0, 24) : 'other'),
                    'body' => isset($message['text']) ? mb_substr((string) $message['text'], 0, 4096) : null,
                    'mid' => mb_substr($message['mid'], 0, 190), 'created_at' => now(), 'updated_at' => now(),
                ]);
                if ($stored === 1 && isset($message['text'])) {
                    $messageId = (int) DB::table('meta_messages')->where('mid', mb_substr($message['mid'], 0, 190))->value('id');
                    app(ShopAssistant::class)->queue($channel, (int) $page->user_id, mb_substr($from, 0, 64), $messageId);
                }
            }
        }
    }

    /** @return list<array<string, mixed>> */
    public function conversations(User $user, string $channel): array
    {
        $pageIds = DB::table('meta_pages')->where('user_id', $user->id)->pluck('id');
        $last = DB::table('meta_messages')->whereIn('meta_page_id', $pageIds)->where('channel', $channel)
            ->selectRaw('meta_page_id, customer_id, max(id) as last_id')->groupBy('meta_page_id', 'customer_id');

        return DB::table('meta_messages as m')->joinSub($last, 'l', 'l.last_id', '=', 'm.id')->orderByDesc('m.id')->limit(100)->get()
            ->map(fn ($m) => ['wa_id' => $m->customer_id, 'name' => $this->storedName($m->meta_page_id, $channel, $m->customer_id),
                'last' => $m->body ?? '['.$m->type.']', 'direction' => $m->direction, 'at' => (string) $m->created_at,
                'open' => $this->windowOpen($m->meta_page_id, $channel, $m->customer_id)])
            ->all();
    }

    /** @return list<array<string, mixed>> */
    public function messages(User $user, string $channel, string $customer): array
    {
        $page = $this->pageFor($user, $channel, $customer);

        return DB::table('meta_messages')->where('meta_page_id', $page->id)->where('channel', $channel)->where('customer_id', $customer)
            ->orderByDesc('id')->limit(200)->get()->reverse()->values()
            ->map(fn ($m) => ['id' => $m->id, 'direction' => $m->direction, 'type' => $m->type, 'body' => $m->body, 'by_bot' => (bool) $m->by_bot, 'at' => (string) $m->created_at])
            ->all();
    }

    public function canReplyFree(User $user, string $channel, string $customer): bool
    {
        try {
            return $this->windowOpen($this->pageFor($user, $channel, $customer)->id, $channel, $customer);
        } catch (RuntimeException) {
            return false;
        }
    }

    /** @return array<string, mixed> */
    /** @param bool $byBot sent by the shop assistant; a reply typed by the merchant pauses the assistant for this customer */
    public function sendText(User $user, string $channel, string $customer, string $text, bool $byBot = false): array
    {
        $page = $this->pageFor($user, $channel, $customer);
        if (! $this->windowOpen($page->id, $channel, $customer)) {
            throw new RuntimeException('window_closed');
        }
        $res = $this->pageApi($page)->post($this->graph('me/messages'), [
            'recipient' => ['id' => $customer], 'messaging_type' => 'RESPONSE', 'message' => ['text' => $text],
        ]);
        $mid = $res->json('message_id');
        if ($res->failed() || ! is_string($mid)) {
            Log::warning('Meta send refused', ['status' => $res->status(), 'code' => $res->json('error.code')]);
            throw new RuntimeException('send_failed');
        }
        $id = DB::table('meta_messages')->insertGetId(['meta_page_id' => $page->id, 'channel' => $channel, 'customer_id' => $customer,
            'direction' => 'out', 'type' => 'text', 'body' => $text, 'mid' => mb_substr($mid, 0, 190), 'by_bot' => $byBot, 'created_at' => now(), 'updated_at' => now()]);
        if (! $byBot) {
            app(ShopAssistant::class)->humanReplied($user->id, $channel, $customer);
        }

        return ['id' => $id, 'direction' => 'out', 'type' => 'text', 'body' => $text, 'by_bot' => $byBot, 'at' => (string) now()];
    }

    public function suggest(User $user, string $channel, string $customer, ?string $hint): string
    {
        $page = $this->pageFor($user, $channel, $customer);
        $history = DB::table('meta_messages')->where('meta_page_id', $page->id)->where('channel', $channel)->where('customer_id', $customer)
            ->orderByDesc('id')->limit(12)->get()->reverse()
            ->map(fn ($m) => ['in' => $m->direction === 'in', 'text' => $m->body ?? '['.$m->type.']'])->values()->all();

        return app(ReplyDrafter::class)->draft($user, (string) $page->name, self::CHANNELS[$channel], $history, $hint);
    }

    /** The merchant's page that this customer wrote to. */
    private function pageFor(User $user, string $channel, string $customer): object
    {
        $pages = DB::table('meta_pages')->where('user_id', $user->id)->get();
        if ($pages->isEmpty()) {
            throw new RuntimeException('not_linked');
        }
        $pageId = DB::table('meta_messages')->whereIn('meta_page_id', $pages->pluck('id'))->where('channel', $channel)
            ->where('customer_id', $customer)->orderByDesc('id')->value('meta_page_id');

        return $pages->firstWhere('id', $pageId) ?? throw new RuntimeException('no_messages');
    }

    private function windowOpen(int $pageId, string $channel, string $customer): bool
    {
        return DB::table('meta_messages')->where('meta_page_id', $pageId)->where('channel', $channel)->where('customer_id', $customer)
            ->where('direction', 'in')->where('created_at', '>', now()->subHours(self::WINDOW_HOURS))->exists();
    }

    private function storedName(int $pageId, string $channel, string $customer): ?string
    {
        return DB::table('meta_messages')->where('meta_page_id', $pageId)->where('channel', $channel)->where('customer_id', $customer)
            ->whereNotNull('contact_name')->orderByDesc('id')->value('contact_name');
    }

    /** The customer's name, asked once from Meta and then kept with their messages. */
    private function nameFor(object $page, string $channel, string $customer): ?string
    {
        $known = $this->storedName($page->id, $channel, $customer);
        if ($known !== null) {
            return $known;
        }
        try {
            $profile = $this->pageApi($page)->get($this->graph($customer), ['fields' => $channel === 'messenger' ? 'first_name,last_name' : 'name,username'])->json();
            $name = trim(($profile['name'] ?? '') ?: (($profile['first_name'] ?? '').' '.($profile['last_name'] ?? '')) ?: ($profile['username'] ?? ''));

            return $name === '' ? null : mb_substr($name, 0, 190);
        } catch (Throwable) {
            return null;
        }
    }

    private function pageApi(object $page): PendingRequest
    {
        return Http::withToken(Crypt::decryptString($page->access_token))->timeout(20);
    }

    private function redirect(): string
    {
        return rtrim((string) config('app.url'), '/').'/api/v1/links/'.self::APP.'/callback';
    }

    private function graph(string $path): string
    {
        return 'https://graph.facebook.com/'.$this->version().'/'.$path;
    }

    private function version(): string
    {
        return (string) config('chatflex.meta.graph_version', 'v21.0');
    }
}
