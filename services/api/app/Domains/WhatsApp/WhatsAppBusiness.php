<?php

namespace App\Domains\WhatsApp;

use App\Domains\Billing\Units;
use App\Domains\Inbox\ReplyDrafter;
use App\Domains\Shop\ShopAssistant;
use App\Models\User;
use Illuminate\Http\Client\PendingRequest;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use RuntimeException;
use Throwable;

/**
 * «أرقام مستضافة»: a merchant's own number, hosted on ChatFlex's WhatsApp Business account.
 *
 * The number is added to our account (verified «الجدار التقني» portfolio, Meta bills us), Meta sends
 * the merchant a code by SMS or voice call, and the merchant types it in the app. The assistant only
 * *suggests* replies; the merchant reads each one and taps send (Meta does not allow a general-purpose
 * AI assistant on WhatsApp, only a business serving its own customers). Text and voice go out only
 * inside the free 24-hour customer-service window; templates outside it are paid from ChatFlex units.
 */
final class WhatsAppBusiness
{
    public const NAME = 'واتساب للأعمال';

    public const WINDOW_HOURS = 24;

    public function available(): bool
    {
        return filled(config('chatflex.whatsapp.waba_id')) && filled(config('chatflex.whatsapp.token'))
            && filled(config('chatflex.whatsapp.app_secret'));
    }

    /** @return array{app: string, name: string, status: string, account: ?string} */
    public function overview(User $user): array
    {
        $row = $this->account($user);
        $status = match (true) {
            $row?->status === 'active' => 'linked',
            $row !== null && $row->status !== 'removed' => 'pending',
            default => $this->available() ? 'available' : 'soon',
        };

        return ['app' => 'whatsapp', 'name' => self::NAME, 'status' => $status,
            'account' => $row ? trim(($row->name ?? '').' '.($row->display_phone ?? '')) : null,
            'coexist' => $this->coexistAvailable(), 'mode' => $row->mode ?? null];
    }

    /** Linking the shop's existing WhatsApp Business app number (it keeps working on the phone). */
    public function coexistAvailable(): bool
    {
        return filled(config('chatflex.whatsapp.signup_config_id')) && filled(config('chatflex.whatsapp.app_id'))
            && filled(config('chatflex.whatsapp.app_secret'));
    }

    /** A page on our site that opens Meta's signup for a WhatsApp Business app number. */
    public function coexistUrl(User $user): string
    {
        if (! $this->coexistAvailable()) {
            throw new RuntimeException('not_available');
        }
        if ($this->account($user)?->status === 'active') {
            throw new RuntimeException('already_linked');
        }
        $state = Crypt::encryptString(json_encode(['u' => $user->id, 'a' => 'wa_coexist', 'e' => now()->addMinutes(30)->timestamp]));

        return url('/whatsapp/connect').'?'.http_build_query(['state' => $state]);
    }

    /**
     * Meta's signup finished in the browser: take the shop's token, subscribe our app to their
     * WhatsApp account and keep the number. No registration: the number stays on the phone app too.
     *
     * @return int the user id
     */
    public function completeCoexist(string $state, string $code, string $wabaId, ?string $phoneNumberId): int
    {
        try {
            $data = json_decode(Crypt::decryptString($state), true, flags: JSON_THROW_ON_ERROR);
        } catch (Throwable) {
            throw new RuntimeException('bad_state');
        }
        if (($data['a'] ?? null) !== 'wa_coexist' || ($data['e'] ?? 0) < now()->timestamp || ! is_int($data['u'] ?? null)) {
            throw new RuntimeException('bad_state');
        }
        if (! preg_match('/^\d{5,40}$/', $wabaId)) {
            throw new RuntimeException('no_number');
        }
        $token = Http::timeout(20)->get($this->graph('oauth/access_token'), [
            'client_id' => config('chatflex.whatsapp.app_id'), 'client_secret' => config('chatflex.whatsapp.app_secret'), 'code' => $code,
        ])->json('access_token');
        if (! is_string($token) || $token === '') {
            throw new RuntimeException('token_failed');
        }
        $shop = Http::withToken($token)->timeout(20);
        if (! filled($phoneNumberId)) {
            $phoneNumberId = $shop->get($this->graph("$wabaId/phone_numbers"), ['fields' => 'id'])->json('data.0.id');
        }
        if (! is_string($phoneNumberId) || ! preg_match('/^\d{5,40}$/', $phoneNumberId)) {
            throw new RuntimeException('no_number');
        }
        $number = $shop->get($this->graph($phoneNumberId), ['fields' => 'display_phone_number,verified_name'])->json();
        $subscribed = $shop->post($this->graph("$wabaId/subscribed_apps"));
        if ($subscribed->failed()) {
            Log::warning('WhatsApp coexist subscribe refused', ['status' => $subscribed->status(), 'code' => $subscribed->json('error.code')]);
            throw new RuntimeException('subscribe_failed');
        }
        DB::table('whatsapp_accounts')->where('phone_number_id', $phoneNumberId)->where('user_id', '!=', $data['u'])->delete();
        DB::table('whatsapp_accounts')->updateOrInsert(['user_id' => $data['u']], [
            'waba_id' => $wabaId, 'phone_number_id' => $phoneNumberId, 'status' => 'active', 'mode' => 'coexist',
            'access_token' => Crypt::encryptString($token),
            'display_phone' => isset($number['display_phone_number']) ? mb_substr('+'.ltrim((string) $number['display_phone_number'], '+'), 0, 40) : null,
            'name' => isset($number['verified_name']) ? mb_substr((string) $number['verified_name'], 0, 190) : null,
            'created_at' => now(), 'updated_at' => now(),
        ]);

        return $data['u'];
    }

    /**
     * Add the merchant's number to our account and have Meta send them a code.
     *
     * @param  string  $cc  country code, e.g. 218
     * @param  string  $number  national number without the leading 0, e.g. 912345678
     */
    public function addNumber(User $user, string $cc, string $number, string $name, string $method): array
    {
        if (! $this->available()) {
            throw new RuntimeException('not_available');
        }
        if (! preg_match('/^\d{1,3}$/', $cc) || ! preg_match('/^\d{6,12}$/', $number)) {
            throw new RuntimeException('bad_phone');
        }
        $phone = '+'.$cc.$number;
        $existing = $this->account($user);
        if ($existing?->status === 'active') {
            throw new RuntimeException('already_linked');
        }
        $id = $existing?->phone_number_id;
        if ($existing === null || $existing->display_phone !== $phone) {
            $res = $this->api()->post($this->graph(config('chatflex.whatsapp.waba_id').'/phone_numbers'),
                ['cc' => $cc, 'phone_number' => $number, 'verified_name' => $name]);
            $id = $res->json('id');
            if ($res->failed() || ! is_string($id)) {
                Log::warning('WhatsApp add number refused', ['status' => $res->status(), 'code' => $res->json('error.code')]);
                throw new RuntimeException('add_failed');
            }
            DB::table('whatsapp_accounts')->updateOrInsert(['user_id' => $user->id], [
                'waba_id' => (string) config('chatflex.whatsapp.waba_id'), 'phone_number_id' => $id, 'status' => 'pending',
                'display_phone' => $phone, 'name' => mb_substr($name, 0, 190), 'created_at' => now(), 'updated_at' => now(),
            ]);
        }
        $code = $this->api()->post($this->graph("$id/request_code"), ['code_method' => $method, 'language' => 'ar']);
        if ($code->failed()) {
            throw new RuntimeException('code_failed');
        }

        return $this->overview($user);
    }

    /** The merchant typed Meta's code: verify it and switch the number on for Cloud API. */
    public function verifyNumber(User $user, string $code): array
    {
        $row = $this->account($user) ?? throw new RuntimeException('not_linked');
        if ($row->status !== 'active') {
            if ($this->api()->post($this->graph("{$row->phone_number_id}/verify_code"), ['code' => $code])->failed()) {
                throw new RuntimeException('bad_code');
            }
            $reg = $this->api()->post($this->graph("{$row->phone_number_id}/register"), ['messaging_product' => 'whatsapp', 'pin' => (string) random_int(100000, 999999)]);
            if ($reg->failed()) {
                Log::warning('WhatsApp register failed', ['status' => $reg->status(), 'code' => $reg->json('error.code')]);
                throw new RuntimeException('register_failed');
            }
            DB::table('whatsapp_accounts')->where('id', $row->id)->update(['status' => 'active', 'updated_at' => now()]);
        }

        return $this->overview($user);
    }

    public function unlink(User $user): void
    {
        $row = $this->account($user);
        if ($row === null) {
            return;
        }
        try {
            if (($row->mode ?? 'hosted') === 'coexist') {
                // The number stays on the shop's phone; only our app stops receiving and sending.
                $this->api($row)->delete($this->graph("{$row->waba_id}/subscribed_apps"));
            } else {
                $this->api()->post($this->graph("{$row->phone_number_id}/deregister"));
            }
        } catch (Throwable) {
            // Forget it here anyway.
        }
        DB::table('whatsapp_accounts')->where('id', $row->id)->delete();
    }

    public function validSignature(string $body, ?string $header): bool
    {
        $secret = (string) config('chatflex.whatsapp.app_secret');

        return $secret !== '' && is_string($header)
            && hash_equals('sha256='.hash_hmac('sha256', $body, $secret), $header);
    }

    /** Store incoming customer messages and delivery updates from Meta's webhook. */
    public function receive(array $payload): void
    {
        foreach ($payload['entry'] ?? [] as $entry) {
            foreach ($entry['changes'] ?? [] as $change) {
                $value = $change['value'] ?? [];
                if (($change['field'] ?? null) === 'account_update') {
                    $this->accountUpdate($entry, $value);

                    continue;
                }
                $account = DB::table('whatsapp_accounts')->where('status', 'active')->where('phone_number_id', (string) ($value['metadata']['phone_number_id'] ?? ''))->first();
                if ($account === null) {
                    continue;
                }
                if (($change['field'] ?? null) === 'smb_message_echoes') {
                    $this->storeEchoes($account, (array) ($value['message_echoes'] ?? []));

                    continue;
                }
                $names = collect($value['contacts'] ?? [])->mapWithKeys(fn ($c) => [(string) ($c['wa_id'] ?? '') => $c['profile']['name'] ?? null]);
                foreach ($value['messages'] ?? [] as $m) {
                    $type = (string) ($m['type'] ?? 'unknown');
                    $from = preg_replace('/\D/', '', (string) ($m['from'] ?? ''));
                    if ($from === '' || DB::table('whatsapp_messages')->where('wamid', $m['id'] ?? '')->exists()) {
                        continue;
                    }
                    $messageId = DB::table('whatsapp_messages')->insertGetId([
                        'whatsapp_account_id' => $account->id, 'wa_id' => mb_substr($from, 0, 32),
                        'contact_name' => is_string($names[$from] ?? null) ? mb_substr($names[$from], 0, 190) : null,
                        'direction' => 'in', 'type' => mb_substr($type, 0, 16),
                        'body' => self::textOf($m, $type), 'media_id' => isset($m[$type]['id']) ? mb_substr((string) $m[$type]['id'], 0, 64) : null,
                        'wamid' => isset($m['id']) ? mb_substr((string) $m['id'], 0, 128) : null,
                        'created_at' => now(), 'updated_at' => now(),
                    ]);
                    if ($type === 'text') {
                        app(ShopAssistant::class)->queue('whatsapp', (int) $account->user_id, mb_substr($from, 0, 32), $messageId);
                    }
                }
                foreach ($value['statuses'] ?? [] as $s) {
                    if (isset($s['id'], $s['status'])) {
                        DB::table('whatsapp_messages')->where('whatsapp_account_id', $account->id)->where('wamid', (string) $s['id'])
                            ->update(['status' => mb_substr((string) $s['status'], 0, 16), 'updated_at' => now()]);
                    }
                }
            }
        }
    }

    /** @return list<array<string, mixed>> one row per customer, newest first */
    public function conversations(User $user): array
    {
        $account = $this->account($user);
        if ($account === null) {
            return [];
        }
        $last = DB::table('whatsapp_messages')->where('whatsapp_account_id', $account->id)
            ->selectRaw('wa_id, max(id) as last_id')->groupBy('wa_id');

        return DB::table('whatsapp_messages as m')->joinSub($last, 'l', 'l.last_id', '=', 'm.id')
            ->orderByDesc('m.id')->limit(100)->get()
            ->map(fn ($m) => ['wa_id' => $m->wa_id, 'name' => $this->nameFor($account->id, $m->wa_id), 'last' => $m->body ?? '['.$m->type.']',
                'direction' => $m->direction, 'at' => (string) $m->created_at, 'open' => $this->windowOpen($account->id, $m->wa_id)])
            ->all();
    }

    /** @return list<array<string, mixed>> */
    public function messages(User $user, string $waId): array
    {
        $account = $this->requireAccount($user);

        return DB::table('whatsapp_messages')->where('whatsapp_account_id', $account->id)->where('wa_id', $waId)
            ->orderByDesc('id')->limit(200)->get()->reverse()->values()
            ->map(fn ($m) => ['id' => $m->id, 'direction' => $m->direction, 'type' => $m->type, 'body' => $m->body, 'status' => $m->status,
                'by_bot' => (bool) $m->by_bot, 'at' => (string) $m->created_at])
            ->all();
    }

    /** Whether a free reply to this customer is still allowed. */
    public function canReplyFree(User $user, string $waId): bool
    {
        $account = $this->account($user);

        return $account !== null && $this->windowOpen($account->id, $waId);
    }

    /** @param bool $byBot sent by the shop assistant; a reply typed by the merchant pauses the assistant for this customer */
    public function sendText(User $user, string $waId, string $text, bool $byBot = false): array
    {
        $account = $this->requireOpen($user, $waId);
        $sent = $this->send($account, $waId, 'text', ['text' => ['preview_url' => false, 'body' => $text]], $text, null, $byBot);
        if (! $byBot) {
            app(ShopAssistant::class)->humanReplied($user->id, 'whatsapp', $waId);
        }

        return $sent;
    }

    /** A voice note: OGG/OPUS shows in WhatsApp as a recorded voice message. */
    public function sendVoice(User $user, string $waId, UploadedFile $file): array
    {
        $account = $this->requireOpen($user, $waId);
        $ogg = str_contains((string) $file->getMimeType(), 'ogg') || str_contains((string) $file->getMimeType(), 'opus');
        $mime = $ogg ? 'audio/ogg' : 'audio/mp4';
        $up = $this->api($account)->attach('file', fopen($file->getRealPath(), 'r'), $ogg ? 'voice.ogg' : 'voice.m4a', ['Content-Type' => $mime])
            ->post($this->graph("{$account->phone_number_id}/media"), ['messaging_product' => 'whatsapp', 'type' => $mime]);
        $mediaId = $up->json('id');
        if ($up->failed() || ! is_string($mediaId)) {
            throw new RuntimeException('upload_failed');
        }

        app(ShopAssistant::class)->humanReplied($user->id, 'whatsapp', $waId);

        return $this->send($account, $waId, 'audio', ['audio' => ['id' => $mediaId] + ($ogg ? ['voice' => true] : [])], null, $mediaId);
    }

    /** The assistant drafts a reply for the merchant to read; it is never sent on its own. */
    public function suggest(User $user, string $waId, ?string $hint): string
    {
        $account = $this->requireAccount($user);
        $history = DB::table('whatsapp_messages')->where('whatsapp_account_id', $account->id)->where('wa_id', $waId)
            ->orderByDesc('id')->limit(12)->get()->reverse()
            ->map(fn ($m) => ['in' => $m->direction === 'in', 'text' => $m->body ?? '['.$m->type.']'])->values()->all();

        return app(ReplyDrafter::class)->draft($user, (string) $account->name, 'واتساب', $history, $hint);
    }

    /**
     * Sends an approved template (needed outside the free 24h window). Meta bills the platform,
     * so the merchant pays first in ChatFlex message units; units come back if Meta refuses.
     *
     * @param  list<string>  $params
     * @return array<string, mixed>
     */
    public function sendTemplate(User $user, string $waId, string $template, string $language, array $params): array
    {
        $account = $this->requireAccount($user);
        $cost = max(1, (int) config('chatflex.whatsapp.template_units', 10));
        $units = app(Units::class);
        $taken = DB::transaction(fn () => $units->take($user->id, $cost, 'whatsapp_template'));
        $components = $params === [] ? [] : [['type' => 'body', 'parameters' => array_map(fn ($p) => ['type' => 'text', 'text' => $p], $params)]];
        try {
            return $this->send($account, $waId, 'template',
                ['template' => ['name' => $template, 'language' => ['code' => $language]] + ($components ? ['components' => $components] : [])],
                $template.($params ? ': '.implode(' | ', $params) : '')) + ['units' => $cost];
        } catch (RuntimeException $e) {
            $units->refund($user->id, $taken, 'whatsapp_template_failed');
            throw $e;
        }
    }

    private function send(object $account, string $waId, string $type, array $content, ?string $body, ?string $mediaId = null, bool $byBot = false): array
    {
        $res = $this->api($account)->post($this->graph("{$account->phone_number_id}/messages"),
            ['messaging_product' => 'whatsapp', 'recipient_type' => 'individual', 'to' => $waId, 'type' => $type] + $content);
        $wamid = $res->json('messages.0.id');
        if ($res->failed() || ! is_string($wamid)) {
            Log::warning('WhatsApp send refused', ['status' => $res->status(), 'code' => $res->json('error.code')]);
            throw new RuntimeException('send_failed');
        }
        $id = DB::table('whatsapp_messages')->insertGetId([
            'whatsapp_account_id' => $account->id, 'wa_id' => $waId, 'direction' => 'out', 'type' => $type,
            'body' => $body, 'media_id' => $mediaId, 'wamid' => mb_substr($wamid, 0, 128), 'status' => 'sent', 'by_bot' => $byBot,
            'created_at' => now(), 'updated_at' => now(),
        ]);

        return ['id' => $id, 'direction' => 'out', 'type' => $type, 'body' => $body, 'status' => 'sent', 'by_bot' => $byBot, 'at' => (string) now()];
    }

    private function account(User $user): ?object
    {
        return DB::table('whatsapp_accounts')->where('user_id', $user->id)->first();
    }

    private function requireAccount(User $user): object
    {
        $row = $this->account($user);
        if ($row?->status !== 'active') {
            throw new RuntimeException('not_linked');
        }

        return $row;
    }

    private function requireOpen(User $user, string $waId): object
    {
        $account = $this->requireAccount($user);
        if (! $this->windowOpen($account->id, $waId)) {
            throw new RuntimeException('window_closed');
        }

        return $account;
    }

    private function windowOpen(int $accountId, string $waId): bool
    {
        return DB::table('whatsapp_messages')->where('whatsapp_account_id', $accountId)->where('wa_id', $waId)
            ->where('direction', 'in')->where('created_at', '>', now()->subHours(self::WINDOW_HOURS))->exists();
    }

    private function nameFor(int $accountId, string $waId): ?string
    {
        return DB::table('whatsapp_messages')->where('whatsapp_account_id', $accountId)->where('wa_id', $waId)
            ->whereNotNull('contact_name')->orderByDesc('id')->value('contact_name');
    }

    /** Hosted numbers use our platform token; a coexistence number uses the shop's own token. */
    private function api(?object $account = null): PendingRequest
    {
        $token = ($account->mode ?? 'hosted') === 'coexist' && filled($account->access_token ?? null)
            ? Crypt::decryptString($account->access_token) : (string) config('chatflex.whatsapp.token');

        return Http::withToken($token)->timeout(20);
    }

    /**
     * Messages the shop typed in the WhatsApp Business app: show them in the inbox, and let the
     * assistant step aside for that customer as if the shop replied from ChatFlex.
     *
     * @param  list<array<string, mixed>>  $echoes
     */
    private function storeEchoes(object $account, array $echoes): void
    {
        foreach ($echoes as $m) {
            $to = preg_replace('/\D/', '', (string) ($m['to'] ?? ''));
            $id = isset($m['id']) ? mb_substr((string) $m['id'], 0, 128) : null;
            if ($to === '' || ($id !== null && DB::table('whatsapp_messages')->where('wamid', $id)->exists())) {
                continue;
            }
            $type = (string) ($m['type'] ?? 'unknown');
            DB::table('whatsapp_messages')->insert([
                'whatsapp_account_id' => $account->id, 'wa_id' => mb_substr($to, 0, 32), 'direction' => 'out',
                'type' => mb_substr($type, 0, 16), 'body' => self::textOf($m, $type), 'wamid' => $id, 'status' => 'sent',
                'created_at' => now(), 'updated_at' => now(),
            ]);
            app(ShopAssistant::class)->humanReplied((int) $account->user_id, 'whatsapp', mb_substr($to, 0, 32));
        }
    }

    /** The shop disconnected ChatFlex from the WhatsApp Business app (or Meta offboarded it). */
    private function accountUpdate(array $entry, array $value): void
    {
        if (in_array($value['event'] ?? null, ['PARTNER_REMOVED', 'ACCOUNT_OFFBOARDED'], true)) {
            DB::table('whatsapp_accounts')->where('mode', 'coexist')->where('waba_id', (string) ($entry['id'] ?? ''))
                ->update(['status' => 'removed', 'access_token' => null, 'updated_at' => now()]);
        }
    }

    private function graph(string $path): string
    {
        return 'https://graph.facebook.com/'.$this->version().'/'.$path;
    }

    private function version(): string
    {
        return (string) (config('chatflex.whatsapp.graph_version') ?: 'v21.0');
    }

    private static function textOf(array $m, string $type): ?string
    {
        $text = match ($type) {
            'text' => $m['text']['body'] ?? null,
            'button' => $m['button']['text'] ?? null,
            'interactive' => $m['interactive']['button_reply']['title'] ?? $m['interactive']['list_reply']['title'] ?? null,
            'image', 'video', 'document' => $m[$type]['caption'] ?? null,
            default => null,
        };

        return is_string($text) ? mb_substr($text, 0, 4000) : null;
    }
}
