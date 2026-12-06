<?php

namespace App\Domains\WhatsApp;

use App\Domains\Ai\AiRuntime;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\ProviderFactory;
use App\Models\User;
use Illuminate\Http\Client\PendingRequest;
use Illuminate\Http\UploadedFile;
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
 * inside the free 24-hour customer-service window; paid sends (templates, business-initiated, calls)
 * are not offered yet.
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
            $row !== null => 'pending',
            default => $this->available() ? 'available' : 'soon',
        };

        return ['app' => 'whatsapp', 'name' => self::NAME, 'status' => $status,
            'account' => $row ? trim(($row->name ?? '').' '.($row->display_phone ?? '')) : null];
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
            $this->api()->post($this->graph("{$row->phone_number_id}/deregister"));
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
                $account = DB::table('whatsapp_accounts')->where('status', 'active')->where('phone_number_id', (string) ($value['metadata']['phone_number_id'] ?? ''))->first();
                if ($account === null) {
                    continue;
                }
                $names = collect($value['contacts'] ?? [])->mapWithKeys(fn ($c) => [(string) ($c['wa_id'] ?? '') => $c['profile']['name'] ?? null]);
                foreach ($value['messages'] ?? [] as $m) {
                    $type = (string) ($m['type'] ?? 'unknown');
                    $from = preg_replace('/\D/', '', (string) ($m['from'] ?? ''));
                    if ($from === '' || DB::table('whatsapp_messages')->where('wamid', $m['id'] ?? '')->exists()) {
                        continue;
                    }
                    DB::table('whatsapp_messages')->insert([
                        'whatsapp_account_id' => $account->id, 'wa_id' => mb_substr($from, 0, 32),
                        'contact_name' => is_string($names[$from] ?? null) ? mb_substr($names[$from], 0, 190) : null,
                        'direction' => 'in', 'type' => mb_substr($type, 0, 16),
                        'body' => self::textOf($m, $type), 'media_id' => isset($m[$type]['id']) ? mb_substr((string) $m[$type]['id'], 0, 64) : null,
                        'wamid' => isset($m['id']) ? mb_substr((string) $m['id'], 0, 128) : null,
                        'created_at' => now(), 'updated_at' => now(),
                    ]);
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
            ->map(fn ($m) => ['id' => $m->id, 'direction' => $m->direction, 'type' => $m->type, 'body' => $m->body, 'status' => $m->status, 'at' => (string) $m->created_at])
            ->all();
    }

    /** Whether a free reply to this customer is still allowed. */
    public function canReplyFree(User $user, string $waId): bool
    {
        $account = $this->account($user);

        return $account !== null && $this->windowOpen($account->id, $waId);
    }

    public function sendText(User $user, string $waId, string $text): array
    {
        $account = $this->requireOpen($user, $waId);

        return $this->send($account, $waId, 'text', ['text' => ['preview_url' => false, 'body' => $text]], $text);
    }

    /** A voice note: OGG/OPUS shows in WhatsApp as a recorded voice message. */
    public function sendVoice(User $user, string $waId, UploadedFile $file): array
    {
        $account = $this->requireOpen($user, $waId);
        $ogg = str_contains((string) $file->getMimeType(), 'ogg') || str_contains((string) $file->getMimeType(), 'opus');
        $mime = $ogg ? 'audio/ogg' : 'audio/mp4';
        $up = $this->api()->attach('file', fopen($file->getRealPath(), 'r'), $ogg ? 'voice.ogg' : 'voice.m4a', ['Content-Type' => $mime])
            ->post($this->graph("{$account->phone_number_id}/media"), ['messaging_product' => 'whatsapp', 'type' => $mime]);
        $mediaId = $up->json('id');
        if ($up->failed() || ! is_string($mediaId)) {
            throw new RuntimeException('upload_failed');
        }

        return $this->send($account, $waId, 'audio', ['audio' => ['id' => $mediaId] + ($ogg ? ['voice' => true] : [])], null, $mediaId);
    }

    /** The assistant drafts a reply for the merchant to read; it is never sent on its own. */
    public function suggest(User $user, string $waId, ?string $hint): string
    {
        $account = $this->requireAccount($user);
        $history = DB::table('whatsapp_messages')->where('whatsapp_account_id', $account->id)->where('wa_id', $waId)
            ->orderByDesc('id')->limit(12)->get()->reverse()
            ->map(fn ($m) => ['role' => $m->direction === 'in' ? 'user' : 'assistant', 'content' => $m->body ?? '['.$m->type.']'])->values()->all();
        if ($history === []) {
            throw new RuntimeException('no_messages');
        }
        $last = array_pop($history);
        // Counts against the merchant's own ChatFlex daily allowance, like a chat message.
        $runtime = app(AiRuntime::class);
        DB::transaction(fn () => $runtime->admit($user->id, (string) $runtime->snapshot()['provider']));
        $system = 'أنت تكتب مسودة رد واحدة لصاحب نشاط تجاري ('.($account->name ?: 'النشاط').') على زبونه في واتساب. '
            .'اكتب بلهجة ليبية مهذبة وقصيرة، عن خدمات هذا النشاط فقط. لا تخترع أسعار أو مواعيد أو معلومات غير موجودة في المحادثة؛ '
            .'إذا ناقصك معلومة اترك مكانها بين قوسين [هكذا]. اكتب نص الرد فقط بدون شرح.'
            .($hint ? ' ملاحظة صاحب النشاط: '.mb_substr($hint, 0, 300) : '');
        $result = app(ProviderFactory::class)->single('openrouter_free', app(AiRuntime::class)->snapshot())
            ->respond(new AiRequest(message: $last['content'], context: ['messages' => $history, 'system' => $system]));

        return trim($result->text);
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
        $taken = DB::transaction(fn () => $this->charge($user->id, $cost));
        $components = $params === [] ? [] : [['type' => 'body', 'parameters' => array_map(fn ($p) => ['type' => 'text', 'text' => $p], $params)]];
        try {
            return $this->send($account, $waId, 'template',
                ['template' => ['name' => $template, 'language' => ['code' => $language]] + ($components ? ['components' => $components] : [])],
                $template.($params ? ': '.implode(' | ', $params) : '')) + ['units' => $cost];
        } catch (RuntimeException $e) {
            DB::transaction(function () use ($user, $taken) {
                foreach ($taken as $subscriptionId => $units) {
                    DB::table('subscriptions')->where('id', $subscriptionId)->increment('units_remaining', $units, ['updated_at' => now()]);
                    DB::table('ledger_entries')->insert(['user_id' => $user->id, 'subscription_id' => $subscriptionId, 'kind' => 'refund',
                        'units' => $units, 'reason' => 'whatsapp_template_failed', 'created_at' => now()]);
                }
            });
            throw $e;
        }
    }

    /**
     * Takes units from the subscriptions ending soonest. Must run inside a transaction.
     *
     * @return array<int, int> units taken per subscription id
     */
    private function charge(int $userId, int $units): array
    {
        $subscriptions = DB::table('subscriptions')->where('user_id', $userId)->where('ends_at', '>', now())
            ->where('units_remaining', '>', 0)->orderBy('ends_at')->orderBy('id')->lockForUpdate()->get(['id', 'units_remaining']);
        if ((int) $subscriptions->sum('units_remaining') < $units) {
            throw new RuntimeException('no_balance');
        }
        $taken = [];
        foreach ($subscriptions as $subscription) {
            if ($units === 0) {
                break;
            }
            $take = min($units, (int) $subscription->units_remaining);
            DB::table('subscriptions')->where('id', $subscription->id)->decrement('units_remaining', $take, ['updated_at' => now()]);
            DB::table('ledger_entries')->insert(['user_id' => $userId, 'subscription_id' => $subscription->id, 'kind' => 'consume',
                'units' => -$take, 'reason' => 'whatsapp_template', 'created_at' => now()]);
            $taken[$subscription->id] = $take;
            $units -= $take;
        }

        return $taken;
    }

    private function send(object $account, string $waId, string $type, array $content, ?string $body, ?string $mediaId = null): array
    {
        $res = $this->api()->post($this->graph("{$account->phone_number_id}/messages"),
            ['messaging_product' => 'whatsapp', 'recipient_type' => 'individual', 'to' => $waId, 'type' => $type] + $content);
        $wamid = $res->json('messages.0.id');
        if ($res->failed() || ! is_string($wamid)) {
            Log::warning('WhatsApp send refused', ['status' => $res->status(), 'code' => $res->json('error.code')]);
            throw new RuntimeException('send_failed');
        }
        $id = DB::table('whatsapp_messages')->insertGetId([
            'whatsapp_account_id' => $account->id, 'wa_id' => $waId, 'direction' => 'out', 'type' => $type,
            'body' => $body, 'media_id' => $mediaId, 'wamid' => mb_substr($wamid, 0, 128), 'status' => 'sent',
            'created_at' => now(), 'updated_at' => now(),
        ]);

        return ['id' => $id, 'direction' => 'out', 'type' => $type, 'body' => $body, 'status' => 'sent', 'at' => (string) now()];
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

    private function api(): PendingRequest
    {
        return Http::withToken((string) config('chatflex.whatsapp.token'))->timeout(20);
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
