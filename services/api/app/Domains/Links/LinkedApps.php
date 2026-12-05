<?php

namespace App\Domains\Links;

use App\Models\User;
use Illuminate\Http\Client\PendingRequest;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use RuntimeException;
use Throwable;

/**
 * ChatFlex Link v1 (docs/LINKED_APPS.md): a customer links their account in one of our own
 * apps, then asks in chat and ChatFlex searches, prices and (only after the customer taps
 * "confirm") orders through that app's API. Tokens are kept encrypted; nothing here ever
 * handles card data.
 */
final class LinkedApps
{
    public const APPS = ['otlop', 'taxista', 'goalmaster', 'facecar'];

    public const NAMES = ['otlop' => 'أطلب', 'taxista' => 'تاكسيستا', 'goalmaster' => 'جول ماستر', 'facecar' => 'فيس كار'];

    /** Linked apps ask for these with a [[APP …]] line in the reply. */
    public const FIND = '[[FIND';

    public const ORDER = '[[ORDER';

    /** The partner app's own Arabic reason for the last refusal («عندك رحلة مفتوحة»…). */
    public ?string $lastError = null;

    public function __construct(private readonly PlaceFinder $places) {}

    public function available(string $app): bool
    {
        return in_array($app, self::APPS, true) && $this->base($app) !== '' && $this->secret($app) !== '';
    }

    /** @return list<array{app: string, name: string, status: string, account: ?string}> */
    public function overview(User $user): array
    {
        $linked = DB::table('linked_accounts')->where('user_id', $user->id)->whereNull('revoked_at')->pluck('name', 'app');

        return array_map(fn (string $app) => [
            'app' => $app, 'name' => self::NAMES[$app],
            'status' => $linked->has($app) ? 'linked' : ($this->available($app) ? 'available' : 'soon'),
            'account' => $linked->get($app),
        ], self::APPS);
    }

    /** @return list<string> */
    public function linkedApps(User $user): array
    {
        return array_values(array_filter(
            DB::table('linked_accounts')->where('user_id', $user->id)->whereNull('revoked_at')->pluck('app')->unique()->all(),
            fn ($app) => $this->available((string) $app),
        ));
    }

    /** The consent page in the partner app, with a state only this server can read. */
    public function authorizeUrl(User $user, string $app): string
    {
        $state = Crypt::encryptString(json_encode(['u' => $user->id, 'a' => $app, 'n' => Str::random(16), 'e' => now()->addMinutes(15)->timestamp]));

        return $this->base($app).'/chatflex/authorize?'.http_build_query(['state' => $state, 'redirect_uri' => $this->redirect($app)]);
    }

    public function redirect(string $app): string
    {
        return rtrim((string) config('app.url'), '/').'/api/v1/links/'.$app.'/callback';
    }

    /** Swaps the one-time code for a token. Returns the linked customer's id. */
    public function complete(string $app, string $code, string $state): int
    {
        try {
            $data = json_decode(Crypt::decryptString($state), true, flags: JSON_THROW_ON_ERROR);
        } catch (Throwable) {
            throw new RuntimeException('bad_state');
        }
        if (($data['a'] ?? null) !== $app || ($data['e'] ?? 0) < now()->timestamp || ! is_int($data['u'] ?? null)) {
            throw new RuntimeException('bad_state');
        }
        $response = $this->http($app)->post('/api/chatflex/token', ['code' => $code, 'client_secret' => $this->secret($app)]);
        $token = $response->successful() ? $response->json('access_token') : null;
        if (! is_string($token) || $token === '') {
            throw new RuntimeException('token_refused');
        }
        DB::transaction(function () use ($data, $app, $token, $response) {
            DB::table('linked_accounts')->where('user_id', $data['u'])->where('app', $app)->whereNull('revoked_at')->update(['revoked_at' => now(), 'updated_at' => now()]);
            DB::table('linked_accounts')->insert([
                'user_id' => $data['u'], 'app' => $app,
                'partner_user_id' => mb_substr((string) $response->json('user.id'), 0, 64) ?: null,
                'name' => mb_substr((string) $response->json('user.name'), 0, 120) ?: null,
                'token' => Crypt::encryptString($token), 'linked_at' => now(), 'created_at' => now(), 'updated_at' => now(),
            ]);
        });

        return $data['u'];
    }

    public function unlink(User $user, string $app): void
    {
        $row = $this->account($user, $app);
        if ($row === null) {
            return;
        }
        try {
            $this->http($app)->withToken(Crypt::decryptString($row->token))->delete('/api/chatflex/v1/token');
        } catch (Throwable) {
            // Unlinked here either way; the partner token is useless without our copy.
        }
        DB::table('linked_accounts')->where('id', $row->id)->update(['revoked_at' => now(), 'updated_at' => now()]);
    }

    /** @return array<string, mixed>|null */
    public function call(User $user, string $app, string $method, string $path, array $body = []): ?array
    {
        $row = $this->account($user, $app);
        if ($row === null || ! $this->available($app)) {
            return null;
        }
        try {
            $request = $this->http($app)->withToken(Crypt::decryptString($row->token));
            $response = $method === 'GET' ? $request->get('/api/chatflex/v1/'.$path, $body) : $request->send($method, '/api/chatflex/v1/'.$path, ['json' => $body]);
        } catch (Throwable) {
            return null;
        }
        if ($response->status() === 401) {
            DB::table('linked_accounts')->where('id', $row->id)->update(['revoked_at' => now(), 'updated_at' => now()]);

            return null;
        }

        $this->lastError = $response->successful() ? null : (is_string($response->json('message_ar')) ? mb_substr($response->json('message_ar'), 0, 200) : null);

        return $response->successful() && is_array($response->json()) ? $response->json() : null;
    }

    /**
     * Search results as short lines the customer (and the assistant, next turn) can read.
     */
    public function find(User $user, string $app, string $query): ?string
    {
        $found = $this->call($user, $app, 'GET', 'search', ['q' => mb_substr($query, 0, 200)]);
        $results = is_array($found['results'] ?? null) ? array_slice($found['results'], 0, 8) : null;
        if ($results === null) {
            return null;
        }
        if ($results === []) {
            return "\n\n🔎 ما لقيت شي في ".self::NAMES[$app].'.';
        }
        $lines = array_map(function ($r, $i) {
            $price = isset($r['price_minor']) && is_numeric($r['price_minor']) ? ' — '.self::money((int) $r['price_minor']) : '';

            return ($i + 1).'. '.mb_substr((string) ($r['title'] ?? ''), 0, 80)
                .(($r['subtitle'] ?? '') !== '' ? ' ('.mb_substr((string) $r['subtitle'], 0, 60).')' : '').$price.' [#'.mb_substr((string) ($r['id'] ?? ''), 0, 40).']';
        }, $results, array_keys($results));

        return "\n\n🔎 من ".self::NAMES[$app].":\n".implode("\n", $lines);
    }

    /**
     * Asks the partner app for a price, kept until the customer confirms.
     *
     * @param  array<string, mixed>  $request
     * @return array<string, mixed>|null the quote as the app shows it
     */
    public function quote(User $user, string $app, array $request): ?array
    {
        $quote = $this->call($user, $app, 'POST', 'quote', $this->places->fill($request));
        if (! is_string($quote['quote_id'] ?? null) || ! is_numeric($quote['total_minor'] ?? null)) {
            return null;
        }
        $shown = [
            'app' => $app, 'app_name' => self::NAMES[$app],
            'summary' => mb_substr((string) ($quote['summary_ar'] ?? ''), 0, 400),
            'lines' => array_map(fn ($l) => ['title' => mb_substr((string) ($l['title'] ?? ''), 0, 80), 'qty' => (int) ($l['qty'] ?? 1), 'price_minor' => (int) ($l['price_minor'] ?? 0)],
                array_slice(is_array($quote['lines'] ?? null) ? array_filter($quote['lines'], 'is_array') : [], 0, 20)),
            'total_minor' => (int) $quote['total_minor'], 'currency' => 'LYD',
            'payment' => mb_substr((string) ($quote['payment_ar'] ?? ''), 0, 80),
        ];
        $id = DB::table('link_quotes')->insertGetId([
            'user_id' => $user->id, 'app' => $app, 'partner_quote_id' => mb_substr($quote['quote_id'], 0, 64), 'quote' => json_encode($shown, JSON_UNESCAPED_UNICODE),
            'idempotency_key' => (string) Str::uuid(), 'expires_at' => isset($quote['expires_at']) ? now()->parse($quote['expires_at']) : now()->addMinutes(15),
            'created_at' => now(), 'updated_at' => now(),
        ]);

        return ['id' => $id] + $shown;
    }

    /**
     * The customer tapped "confirm": the order is placed once, whatever happens after.
     *
     * @return array{order_id: string, status: string, summary: string}|null
     */
    public function confirm(User $user, int $quoteId): ?array
    {
        $quote = DB::table('link_quotes')->where('id', $quoteId)->where('user_id', $user->id)->first();
        if ($quote === null || ($quote->status === 'open' && $quote->expires_at !== null && now()->greaterThan($quote->expires_at))) {
            return null;
        }
        if ($quote->status === 'ordered') {
            return ['order_id' => (string) $quote->order_id, 'status' => 'placed', 'summary' => ''];
        }
        $order = $this->call($user, $quote->app, 'POST', 'orders', ['quote_id' => $quote->partner_quote_id, 'idempotency_key' => $quote->idempotency_key]);
        if (! is_scalar($order['order_id'] ?? null)) {
            return null;
        }
        DB::table('link_quotes')->where('id', $quote->id)->update(['status' => 'ordered', 'order_id' => mb_substr((string) $order['order_id'], 0, 64), 'updated_at' => now()]);

        return ['order_id' => (string) $order['order_id'], 'status' => (string) ($order['status'] ?? 'placed'), 'summary' => mb_substr((string) ($order['summary_ar'] ?? ''), 0, 400)];
    }

    /** What the assistant is told when the customer has linked apps. */
    public static function instruction(array $apps): string
    {
        $names = implode('، ', array_map(fn ($a) => self::NAMES[$a].' ('.$a.')', $apps));

        return "\n\nالشخص رابط حسابه في تطبيقاتنا: {$names}. لو طلب يدوّر على حاجة فيهم، كمّل ردك بسطر لحاله في الآخر: "
            .'[[FIND app]] كلمات البحث (مثلاً: [[FIND otlop]] بيتزا). النتائج تطلعله تحت ردك وفيها أرقام [#…]. '
            .'للتاكسي (taxista) ما تدوّرش: لو عندك مكان الركوب والوصول جهّز الطلب طول، ولو ناقص واحد اسأله عليه. '
            .'لو اختار حاجة واضحة وتبي تجهزله الطلب، كمّل بسطر: [[ORDER app]] ومعاه JSON الطلب حسب التطبيق '
            .'(otlop: {"store_id","items":[{"product_id","qty"}],"address":{"text"}} ، taxista: {"pickup":{"text"},"dropoff":{"text"}} (اكتب المكان بالمدينة، مثلاً «حي الأندلس، طرابلس») ، '
            .'goalmaster: {"pitch_id","date","start","hours"} ، facecar: {"car_id","action":"contact" ولا "offer","amount_minor" للعرض بالدرهم,"note"} — فيس كار بيع بس، ما فيهاش كراء). '
            .'الطلب ما يتنفذش إلا لما الشخص يضغط «تأكيد» على البطاقة، فما تقولش إنه تطلب.';
    }

    /**
     * Pulls a [[FIND app]] or [[ORDER app]] line out of a reply.
     *
     * @return array{text: string, find: ?array{app: string, query: string}, order: ?array{app: string, request: array<string, mixed>}}
     */
    public static function extract(string $reply): array
    {
        $find = null;
        $order = null;
        $text = preg_replace_callback('/^\s*\[\[(FIND|ORDER)\s+([a-z]+)\]\]\s*(.*)$/mu', function ($m) use (&$find, &$order) {
            if (! in_array($m[2], self::APPS, true)) {
                return '';
            }
            if ($m[1] === 'FIND' && $find === null && trim($m[3]) !== '') {
                $find = ['app' => $m[2], 'query' => trim($m[3])];
            }
            if ($m[1] === 'ORDER' && $order === null) {
                $json = json_decode(trim($m[3]), true);
                if (is_array($json)) {
                    $order = ['app' => $m[2], 'request' => $json];
                }
            }

            return '';
        }, $reply) ?? $reply;

        return ['text' => rtrim($text), 'find' => $find, 'order' => $order];
    }

    public static function money(int $minor): string
    {
        return rtrim(rtrim(number_format($minor / 1000, 3, '.', ''), '0'), '.').' د.ل';
    }

    private function account(User $user, string $app): ?object
    {
        return DB::table('linked_accounts')->where('user_id', $user->id)->where('app', $app)->whereNull('revoked_at')->latest('id')->first();
    }

    private function http(string $app): PendingRequest
    {
        return Http::baseUrl($this->base($app))->acceptJson()->asJson()->connectTimeout(5)->timeout(20)->withOptions(['allow_redirects' => false]);
    }

    private function base(string $app): string
    {
        return rtrim((string) config("chatflex.links.apps.{$app}.base_url", ''), '/');
    }

    private function secret(string $app): string
    {
        return (string) config("chatflex.links.apps.{$app}.secret", '');
    }
}
