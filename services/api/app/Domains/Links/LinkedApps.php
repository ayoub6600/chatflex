<?php

namespace App\Domains\Links;

use App\Models\User;
use Illuminate\Http\Client\PendingRequest;
use Illuminate\Support\Facades\Cache;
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

    /** Order statuses after which nothing changes any more (all four apps). */
    public const FINAL = ['completed', 'cancelled', 'canceled', 'delivered', 'closed', 'sold', 'rejected', 'finished', 'done', 'expired'];

    /** Cancellable when the partner app does not say (`can_cancel` missing). */
    public const CANCELLABLE = ['placed', 'pending', 'new', 'searching', 'driver_coming'];

    public const ORDER = '[[ORDER';

    /** A card waiting for the customer's location. */
    private const LOCATING = 'locating';

    /** Apps whose own phone app shows the consent screen (one tap, no password). */
    public const APP_CONSENT = [
        'taxista' => 'taxistarider://open/chatflex/authorize',
        'goalmaster' => 'goalmaster://open/chatflex/authorize',
        'otlop' => 'otlopcustomer://open/chatflex/authorize',
        'facecar' => 'facecar://chatflex/authorize',
    ];

    /** The partner app's own Arabic reason for the last refusal («عندك رحلة مفتوحة»…). */
    public ?string $lastError = null;

    public function __construct(private readonly PlaceFinder $places, private readonly CurrentLocation $here) {}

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
        return $this->authorizeLinks($user, $app)['url'];
    }

    /**
     * The web consent page, plus the partner's own phone app screen where it has one
     * (the phone tries the app first and falls back to the web page).
     *
     * @return array{url: string, app_url: ?string}
     */
    public function authorizeLinks(User $user, string $app): array
    {
        $state = Crypt::encryptString(json_encode(['u' => $user->id, 'a' => $app, 'n' => Str::random(16), 'e' => now()->addMinutes(15)->timestamp]));
        $query = http_build_query(['state' => $state, 'redirect_uri' => $this->redirect($app)]);

        return ['url' => $this->base($app).'/chatflex/authorize?'.$query, 'app_url' => isset(self::APP_CONSENT[$app]) ? self::APP_CONSENT[$app].'?'.$query : null];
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
    public function call(User $user, string $app, string $method, string $path, array $body = [], ?int $timeout = null): ?array
    {
        $row = $this->account($user, $app);
        if ($row === null || ! $this->available($app)) {
            return null;
        }
        try {
            $request = $this->http($app)->withToken(Crypt::decryptString($row->token));
            if ($timeout !== null) {
                $request = $request->timeout($timeout);
            }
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
     * An order the assistant wrote: its price card, or («خذ موقعي الحالي») a card whose button shares
     * the phone's location first. Null when it can't be prepared ($lastError says why).
     *
     * @param  array<string, mixed>  $request
     * @param  bool  $canLocate  this app version knows the location card
     * @return array<string, mixed>|null
     */
    public function prepare(User $user, string $app, array $request, bool $canLocate): ?array
    {
        $this->lastError = null;
        $request = $this->here->fill($user, $request);
        if (! CurrentLocation::wanted($request)) {
            return $this->quote($user, $app, $request);
        }
        if (! $canLocate) {
            $this->lastError = 'حدّث التطبيق باش ناخذو موقعك، ولا اكتبلي اسم المنطقة ومعلم قريب.';

            return null;
        }
        $shown = ['app' => $app, 'app_name' => self::NAMES[$app], 'needs_location' => true];
        $id = DB::table('link_quotes')->insertGetId([
            'user_id' => $user->id, 'app' => $app, 'partner_quote_id' => '', 'status' => self::LOCATING,
            'quote' => json_encode($shown + ['request' => $request], JSON_UNESCAPED_UNICODE),
            'idempotency_key' => (string) Str::uuid(), 'created_at' => now(), 'updated_at' => now(),
        ]);

        return ['id' => $id] + $shown;
    }

    /** Whether the customer's current location is here (shared in the last few minutes). */
    public function located(User $user): bool
    {
        return $this->here->get($user) !== null;
    }

    /**
     * The customer shared their location for a waiting card: the real price card takes its place.
     *
     * @return array<string, mixed>|null
     */
    public function locate(User $user, int $quoteId): ?array
    {
        $row = DB::table('link_quotes')->where('id', $quoteId)->where('user_id', $user->id)->where('status', self::LOCATING)->first();
        $request = $row === null ? null : (json_decode($row->quote, true)['request'] ?? null);
        if (! is_array($request)) {
            return null;
        }
        $request = $this->here->fill($user, $request);
        $quote = CurrentLocation::wanted($request) ? null : $this->quote($user, $row->app, $request);
        if ($quote !== null) {
            DB::table('link_quotes')->where('id', $row->id)->update(['status' => 'replaced', 'updated_at' => now()]);
            DB::table('link_quotes')->where('id', $quote['id'])->update(['message_id' => $row->message_id]);
        }

        return $quote;
    }

    /**
     * Asks the partner app for a price, kept until the customer confirms.
     *
     * @param  array<string, mixed>  $request
     * @return array<string, mixed>|null the quote as the app shows it
     */
    public function quote(User $user, string $app, array $request): ?array
    {
        $request = $this->places->fill($request, $app === 'taxista' ? $this->knownPlaces($user, $app) : []);
        $lost = $app === 'taxista' && config('chatflex.links.geocode', true) ? PlaceFinder::missing($request) : null;
        if ($lost !== null) {
            $this->lastError = 'ما لقيتش «'.mb_substr($lost, 0, 60).'» على الخريطة. اكتبلي المنطقة ولا معلم معروف قريب منها';

            return null;
        }
        $quote = $this->call($user, $app, 'POST', 'quote', $request);
        $open = ($quote['open_ride'] ?? false) === true;
        if (! is_string($quote['quote_id'] ?? null) || (! $open && ! is_numeric($quote['total_minor'] ?? null))) {
            return null;
        }
        $shown = [
            'app' => $app, 'app_name' => self::NAMES[$app],
            'summary' => mb_substr((string) ($quote['summary_ar'] ?? ''), 0, 400),
            'lines' => array_map(fn ($l) => ['title' => mb_substr((string) ($l['title'] ?? ''), 0, 80), 'qty' => (int) ($l['qty'] ?? 1), 'price_minor' => (int) ($l['price_minor'] ?? 0)],
                array_slice(is_array($quote['lines'] ?? null) ? array_filter($quote['lines'], 'is_array') : [], 0, 20)),
            'total_minor' => $open ? null : (int) $quote['total_minor'], 'currency' => 'LYD',
            'payment' => mb_substr((string) ($quote['payment_ar'] ?? ''), 0, 80),
        ] + ($app === 'taxista' ? self::ride($quote, $request) : []);
        $id = DB::table('link_quotes')->insertGetId([
            'user_id' => $user->id, 'app' => $app, 'partner_quote_id' => mb_substr($quote['quote_id'], 0, 64), 'quote' => json_encode($shown, JSON_UNESCAPED_UNICODE),
            'idempotency_key' => (string) Str::uuid(), 'expires_at' => isset($quote['expires_at']) ? now()->parse($quote['expires_at']) : now()->addMinutes(15),
            'created_at' => now(), 'updated_at' => now(),
        ]);

        return ['id' => $id] + $shown;
    }

    /**
     * The same trip again with another ride type the customer picked on the card.
     *
     * @return array<string, mixed>|null the new quote
     */
    public function requote(User $user, int $quoteId, string $rideType): ?array
    {
        $old = DB::table('link_quotes')->where('id', $quoteId)->where('user_id', $user->id)->where('status', 'open')->first();
        $shown = $old === null ? null : json_decode($old->quote, true);
        if (! is_array($shown) || ! is_array($shown['route'] ?? null)) {
            return null;
        }
        $request = array_filter(['pickup' => $shown['route']['from'] ?? null, 'dropoff' => $shown['route']['to'] ?? null]) + ['ride_type' => $rideType];
        $quote = $this->quote($user, $old->app, $request);
        if ($quote !== null) {
            DB::table('link_quotes')->where('id', $old->id)->update(['status' => 'replaced', 'updated_at' => now()]);
            DB::table('link_quotes')->where('id', $quote['id'])->update(['message_id' => $old->message_id]);
        }

        return $quote;
    }

    /**
     * Trip details for the card: the from/to points (for the map), the ride type with the
     * other choices, and the meter when the destination is left open.
     *
     * @param  array<string, mixed>  $quote
     * @param  array<string, mixed>  $request
     * @return array<string, mixed>
     */
    private static function ride(array $quote, array $request): array
    {
        $point = function ($spot) {
            if (! is_array($spot) || ! is_string($spot['text'] ?? null)) {
                return null;
            }

            return ['text' => mb_substr($spot['text'], 0, 120)] + (is_numeric($spot['lat'] ?? null) && is_numeric($spot['lng'] ?? null) ? ['lat' => (float) $spot['lat'], 'lng' => (float) $spot['lng']] : []);
        };
        $meter = is_array($quote['meter'] ?? null) ? array_map('intval', array_intersect_key(array_filter($quote['meter'], 'is_numeric'), array_flip(['opening_minor', 'included_km', 'per_km_minor', 'wait_free_minutes', 'wait_per_min_minor']))) : null;
        if ($meter !== null && is_string($quote['meter']['text_ar'] ?? null)) {
            $meter['text'] = mb_substr($quote['meter']['text_ar'], 0, 200);
        }
        $options = array_values(array_filter(array_map(fn ($o) => is_array($o) && is_string($o['ride_type'] ?? null) ? [
            'ride_type' => mb_substr($o['ride_type'], 0, 40), 'title' => mb_substr((string) ($o['title'] ?? $o['ride_type']), 0, 40),
            'price_minor' => is_numeric($o['price_minor'] ?? null) ? (int) $o['price_minor'] : null,
        ] : null, array_slice(is_array($quote['options'] ?? null) ? $quote['options'] : [], 0, 6))));
        $type = is_string($quote['ride_type'] ?? null) ? mb_substr($quote['ride_type'], 0, 40) : null;
        $title = collect($options)->firstWhere('ride_type', $type)['title'] ?? $quote['ride_type_ar'] ?? null;

        return [
            'route' => array_filter(['from' => $point($request['pickup'] ?? null), 'to' => $point($request['dropoff'] ?? null)]),
            'open_ride' => ($quote['open_ride'] ?? false) === true,
            'meter' => $meter ?: null,
            'ride_type' => $type, 'ride_type_title' => is_string($title) ? mb_substr($title, 0, 40) : null,
            'options' => $options,
        ];
    }

    /**
     * The customer tapped "confirm": the order is placed once, whatever happens after.
     *
     * @return array{order_id: string, status: string, summary: string}|null
     */
    public function confirm(User $user, int $quoteId): ?array
    {
        $quote = DB::table('link_quotes')->where('id', $quoteId)->where('user_id', $user->id)->first();
        if ($quote === null || ! in_array($quote->status, ['open', 'ordered'], true) || ($quote->status === 'open' && $quote->expires_at !== null && now()->greaterThan($quote->expires_at))) {
            return null;
        }
        if ($quote->status === 'ordered') {
            return ['order_id' => (string) $quote->order_id, 'status' => (string) ($quote->order_status ?? 'placed'), 'summary' => '', 'order' => $this->orderView($quote)];
        }
        $order = $this->call($user, $quote->app, 'POST', 'orders', ['quote_id' => $quote->partner_quote_id, 'idempotency_key' => $quote->idempotency_key]);
        if (! is_scalar($order['order_id'] ?? null)) {
            return null;
        }
        DB::table('link_quotes')->where('id', $quote->id)->update(['status' => 'ordered', 'order_id' => mb_substr((string) $order['order_id'], 0, 64), 'updated_at' => now()]);
        $this->remember($quote->id, $order + ['status' => 'placed']);
        Cache::forget($this->contextKey($user, $quote->app));

        return ['order_id' => (string) $order['order_id'], 'status' => (string) ($order['status'] ?? 'placed'), 'summary' => mb_substr((string) ($order['summary_ar'] ?? ''), 0, 400),
            'order' => $this->orderView(DB::table('link_quotes')->where('id', $quote->id)->first()),
            'save_place' => $quote->app === 'taxista' ? $this->unsavedDropoff($user, json_decode($quote->quote, true)) : null];
    }

    /**
     * After a ride, the destination the customer may want to keep («تبي نحفظوا المكان هذا؟»),
     * unless it is already one of their saved places.
     *
     * @return array{text: string, lat: float, lng: float}|null
     */
    private function unsavedDropoff(User $user, mixed $shown): ?array
    {
        $to = is_array($shown) ? ($shown['route']['to'] ?? null) : null;
        if (! is_array($to) || ! isset($to['lat'], $to['lng'], $to['text'])) {
            return null;
        }
        foreach ($this->places($user, 'taxista')['saved'] as $place) {
            if (abs($place['lat'] - $to['lat']) < 0.0015 && abs($place['lng'] - $to['lng']) < 0.0015) {
                return null;
            }
        }

        return ['text' => $to['text'], 'lat' => $to['lat'], 'lng' => $to['lng']];
    }

    /**
     * Saves a place in the partner app («البيت»، «الخدمة»), shared with the app's own favorites.
     *
     * @param  array{name: string, text: string, lat: float, lng: float}  $place
     */
    public function savePlace(User $user, string $app, array $place): bool
    {
        $saved = $this->call($user, $app, 'POST', 'places', $place) !== null;
        Cache::forget($this->contextKey($user, $app));

        return $saved;
    }

    /**
     * The customer's saved and recent places in the partner app.
     *
     * @return array{saved: list<array{name: string, text: string, lat: float, lng: float}>, recent: list<array{name: string, text: string, lat: float, lng: float}>}
     */
    public function places(User $user, string $app): array
    {
        $found = $this->call($user, $app, 'GET', 'places') ?? [];
        $clean = fn ($list) => array_values(array_filter(array_map(fn ($p) => is_array($p) && is_numeric($p['lat'] ?? null) && is_numeric($p['lng'] ?? null) ? [
            'name' => mb_substr((string) ($p['name'] ?? ''), 0, 40), 'text' => mb_substr((string) ($p['text'] ?? ''), 0, 120),
            'lat' => (float) $p['lat'], 'lng' => (float) $p['lng'],
        ] : null, array_slice(is_array($list) ? $list : [], 0, 8))));

        return ['saved' => $clean($found['saved'] ?? []), 'recent' => $clean($found['recent'] ?? [])];
    }

    /**
     * What the assistant should know about the customer in each linked app before it orders
     * (Taxista: saved places, recent drops, usual ride type and pickup), cached a few minutes.
     *
     * @param  list<string>  $apps
     */
    public function context(User $user, array $apps): string
    {
        $orders = $this->ordersContext($user, $apps);
        if (! in_array('taxista', $apps, true)) {
            return $orders;
        }

        return $orders.(string) Cache::remember($this->contextKey($user, 'taxista'), now()->addMinutes(5), function () use ($user) {
            $places = $this->places($user, 'taxista');
            $prefs = $this->call($user, 'taxista', 'GET', 'prefs') ?? [];
            $name = fn ($p) => $p['name'] !== '' ? $p['name'].' ('.$p['text'].')' : $p['text'];
            $lines = [];
            if ($places['saved'] !== []) {
                $lines[] = 'أماكنه المحفوظة في تاكسيستا: '.implode('، ', array_map($name, $places['saved'])).'. لو قال اسم واحد منهم (مثلاً «البيت») اكتبه كيف هو في text.';
            }
            if ($places['recent'] !== []) {
                $lines[] = 'آخر أماكن وصلها: '.implode('، ', array_map(fn ($p) => $p['text'], $places['recent'])).'.';
            }
            $pickup = $prefs['usual_pickup'] ?? $prefs['pickup'] ?? null;
            if (is_array($pickup) && is_string($pickup['text'] ?? null) && $pickup['text'] !== '') {
                $lines[] = 'مكان ركوبه المعتاد: '.mb_substr($pickup['text'], 0, 120).'. اقترحه عليه بس لو ما حددش منين يركب.';
            }
            $type = $prefs['ride_type'] ?? null;
            if (is_array($type) && is_string($type['title'] ?? null) && is_scalar($type['id'] ?? null)) {
                $lines[] = 'آخر نوع رحلة استعمله: '.mb_substr($type['title'], 0, 40).' (ride_type: "'.mb_substr((string) $type['id'], 0, 64).'").';
            }

            return $lines === [] ? '' : "\n\n".implode("\n", $lines);
        });
    }

    /** @return list<array{name: string, text: string, lat: float, lng: float}> */
    private function knownPlaces(User $user, string $app): array
    {
        $places = $this->places($user, $app);

        return [...$places['saved'], ...$places['recent']];
    }

    private function contextKey(User $user, string $app): string
    {
        return 'links:context:'.$app.':'.$user->id;
    }

    /** What the assistant is told when the customer has linked apps. */
    public static function instruction(array $apps): string
    {
        $names = implode('، ', array_map(fn ($a) => self::NAMES[$a].' ('.$a.')', $apps));

        return "\n\nالشخص رابط حسابه في تطبيقاتنا: {$names}. لو طلب يدوّر على حاجة فيهم، كمّل ردك بسطر لحاله في الآخر: "
            .'[[FIND app]] كلمات البحث (مثلاً: [[FIND otlop]] بيتزا). النتائج تطلعله تحت ردك وفيها أرقام [#…]. '
            .'للتاكسي (taxista) ما تدوّرش: لو عندك مكان الركوب والوصول جهّز الطلب طول، ولو ناقص حاجة اسأله في جملة وحدة: «نركبوك من موقعك الحالي؟ ووين ماشي؟». '
            .'تقدر تاخذ موقعه الحالي من تلفونه: لو قال «خذ موقعي» ولا «من مكاني» ولا «من هني» ولا وافق، حط "pickup":{"current":true} (وفي otlop "address":{"current":true}) وجهّز الطلب طول، والتطبيق يطلعله زر ياخذ الموقع. '
            .'ما تقولش أبداً إنك ما تقدرش تاخذ موقعه، وما تطلبش منه اسم المكان بعد ما قالك خذ موقعي. '
            .'لو قال «رحلة مفتوحة» ولا ما عندهش وجهة محددة، جهّز الطلب من غير dropoff (تمشي بالعداد). '
            .'المعالم كيف «جامع كذا» ولا «مستشفى كذا» اكتبها بالاسم والمنطقة والمدينة (مثلاً «جامع مولاي محمد، طرابلس»). '
            .'ما تسألهش على نوع الرحلة: لو تعرف معرّف آخر نوع استعمله حطه في "ride_type"، وهو يقدر يبدله من البطاقة. '
            .'لو اختار حاجة واضحة وتبي تجهزله الطلب، كمّل بسطر: [[ORDER app]] ومعاه JSON الطلب حسب التطبيق '
            .'(otlop: {"store_id","items":[{"product_id","qty"}],"address":{"text"}} ، taxista: {"pickup":{"text"},"dropoff":{"text"},"ride_type"} (dropoff يتشال في الرحلة المفتوحة) (اكتب المكان بالمدينة، مثلاً «حي الأندلس، طرابلس») ، '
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

    /** The offer card belongs to this chat message, so it comes back when the chat is reopened. */
    public function attach(int $quoteId, int $messageId): void
    {
        DB::table('link_quotes')->where('id', $quoteId)->whereNull('message_id')->update(['message_id' => $messageId]);
    }

    /**
     * Cards for a reopened chat: assistant message id → the card as it stands now
     * (still open, expired, or ordered with the order's last known status).
     *
     * @param  list<int>  $messageIds
     * @return array<int, array<string, mixed>>
     */
    public function cardsFor(User $user, array $messageIds): array
    {
        if ($messageIds === []) {
            return [];
        }
        $cards = [];
        $rows = DB::table('link_quotes')->where('user_id', $user->id)->whereIn('message_id', $messageIds)->where('status', '!=', 'replaced')->orderBy('id')->get();
        foreach ($rows as $row) {
            $shown = json_decode($row->quote, true);
            $expired = $row->status === 'open' && $row->expires_at !== null && now()->greaterThan($row->expires_at);
            unset($shown['request']);
            $cards[(int) $row->message_id] = ['id' => (int) $row->id] + (is_array($shown) ? $shown : []) + [
                'state' => $expired ? 'expired' : (string) $row->status,
                'order' => $row->status === 'ordered' ? $this->orderView($row) : null,
            ];
        }

        return $cards;
    }

    /**
     * «وين وصل طلبي؟»: the order's status asked fresh from the partner app (at most every 10 seconds).
     *
     * @return array<string, mixed>|null
     */
    public function track(User $user, int $quoteId): ?array
    {
        $row = $this->ordered($user, $quoteId);

        return $row === null ? null : $this->orderView($this->refresh($user, $row, 10));
    }

    /**
     * «إلغاء الطلب» on the card. The partner app decides whether it can still be cancelled
     * (Taxista: only before the trip starts) and its reason is shown otherwise.
     *
     * @return array<string, mixed>|null
     */
    public function cancel(User $user, int $quoteId): ?array
    {
        $row = $this->ordered($user, $quoteId);
        if ($row === null) {
            return null;
        }
        $done = $this->call($user, $row->app, 'POST', 'orders/'.rawurlencode((string) $row->order_id).'/cancel');
        if ($done === null) {
            $this->lastError ??= 'ما قدرناش نلغوا الطلب، جرّب من التطبيق نفسه.';

            return null;
        }
        $this->remember($row->id, ['can_cancel' => false] + $done + ['status' => 'cancelled', 'status_ar' => 'تلغى الطلب']);
        Cache::forget($this->contextKey($user, $row->app));

        return $this->orderView(DB::table('link_quotes')->where('id', $row->id)->first());
    }

    private function ordered(User $user, int $quoteId): ?object
    {
        return DB::table('link_quotes')->where('id', $quoteId)->where('user_id', $user->id)->where('status', 'ordered')->whereNotNull('order_id')->first();
    }

    /** Asks the partner app for the order's status unless it is final or was asked less than $minAge seconds ago. */
    private function refresh(User $user, object $row, int $minAge, ?int $timeout = null): object
    {
        $fresh = $row->status_checked_at !== null && now()->diffInSeconds($row->status_checked_at, true) < $minAge;
        if (in_array($row->order_status, self::FINAL, true) || $fresh) {
            return $row;
        }
        $found = $this->call($user, $row->app, 'GET', 'orders/'.rawurlencode((string) $row->order_id), [], $timeout);
        if ($found === null) {
            return $row;
        }
        $this->remember($row->id, $found);

        return DB::table('link_quotes')->where('id', $row->id)->first() ?? $row;
    }

    /** @param  array<string, mixed>  $order  the partner app's order answer */
    private function remember(int $id, array $order): void
    {
        $status = is_string($order['status'] ?? null) ? mb_substr($order['status'], 0, 24) : null;
        $update = ['status_checked_at' => now(), 'updated_at' => now(),
            'can_cancel' => array_key_exists('can_cancel', $order) ? $order['can_cancel'] === true : in_array($status, self::CANCELLABLE, true)];
        if ($status !== null) {
            $update['order_status'] = $status;
        }
        if (is_string($order['status_ar'] ?? null) && $order['status_ar'] !== '') {
            $update['order_status_ar'] = mb_substr($order['status_ar'], 0, 120);
        }
        DB::table('link_quotes')->where('id', $id)->update($update);
    }

    /** @return array{order_id: string, status: string, status_ar: string, can_cancel: bool, active: bool} */
    private function orderView(object $row): array
    {
        $status = (string) ($row->order_status ?? 'placed');

        return ['order_id' => (string) $row->order_id, 'status' => $status, 'status_ar' => (string) ($row->order_status_ar ?? ''),
            'can_cancel' => (bool) $row->can_cancel && ! in_array($status, self::FINAL, true), 'active' => ! in_array($status, self::FINAL, true)];
    }

    /**
     * The customer's orders from the last day with a fresh status, for the voice call
     * («وين وصل طلبي؟», «الغيه»).
     *
     * @return list<array{quote_id: int, app: string, app_name: string, summary: string, status: string, can_cancel: bool, active: bool}>
     */
    public function recentOrders(User $user): array
    {
        $rows = DB::table('link_quotes')->where('user_id', $user->id)->where('status', 'ordered')->whereNotNull('order_id')
            ->whereIn('app', $this->linkedApps($user))->where('created_at', '>=', now()->subDay())->orderByDesc('id')->limit(3)->get();
        $orders = [];
        foreach ($rows as $row) {
            $row = $this->refresh($user, $row, 15, 4);
            $shown = json_decode($row->quote, true);
            $view = $this->orderView($row);
            $orders[] = ['quote_id' => (int) $row->id, 'app' => (string) $row->app, 'app_name' => self::NAMES[$row->app] ?? (string) $row->app,
                'summary' => mb_substr((string) (is_array($shown) ? ($shown['summary'] ?? '') : ''), 0, 160),
                'status' => $view['status_ar'] !== '' ? $view['status_ar'] : $view['status'],
                'can_cancel' => $view['can_cancel'], 'active' => $view['active']];
        }

        return $orders;
    }

    /** Today's orders with their status, so «وين وصل طلبي؟» gets a real answer. */
    private function ordersContext(User $user, array $apps): string
    {
        $rows = DB::table('link_quotes')->where('user_id', $user->id)->where('status', 'ordered')->whereNotNull('order_id')
            ->whereIn('app', $apps)->where('created_at', '>=', now()->subDay())->orderByDesc('id')->limit(3)->get();
        $lines = [];
        foreach ($rows as $row) {
            $row = $this->refresh($user, $row, 60, 4);
            $shown = json_decode($row->quote, true);
            $status = $row->order_status_ar ?: ($row->order_status ?: 'تطلب');
            $lines[] = '- '.(self::NAMES[$row->app] ?? $row->app).': '.mb_substr((string) (is_array($shown) ? ($shown['summary'] ?? '') : ''), 0, 120)
                .' — الحالة: '.$status.($row->can_cancel ? ' (يقدر يلغيه)' : '');
        }

        return $lines === [] ? '' : "\n\nطلباته الأخيرة من التطبيقات المربوطة:\n".implode("\n", $lines)
            ."\nلو سأل وين وصل طلبه، رد من الحالة هذي بكلام بسيط. لو يبي يلغيه، قوله يضغط «إلغاء الطلب» على بطاقة الطلب في المحادثة، وما تقولش إنك لغيته.";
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
