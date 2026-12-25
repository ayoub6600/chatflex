<?php

namespace App\Domains\Ai\Live;

use App\Domains\Links\LinkedApps;
use App\Domains\Market\MarketPrices;
use App\Domains\Memory\PersonalMemory;
use App\Models\Conversation;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Throwable;

/**
 * What the octopus can DO while it talks, not only say: show its feelings on its face, end the call
 * when asked, remember the customer between calls, write long answers into the chat, read today's
 * prices, and find, order, track and cancel in the linked apps (Otlop, Taxista…).
 *
 * The declarations are locked into the call's token (a modified app can't add tools). The phone runs
 * the face and hang-up tools itself and relays the rest here; every action is re-checked against the
 * account, and an order is placed or cancelled only when the customer's own last words said yes.
 */
final class LiveTools
{
    /** Run on the phone: the octopus's face follows how the talk feels. */
    public const FEELING = 'show_feeling';

    /** Run on the phone: «سكّر» / «باي» ends the call once the goodbye is heard. */
    public const END_CALL = 'end_call';

    /**
     * Run on the phone: «عيون الأخطبوط» looks at every new picture by itself; when nothing is worth
     * saying it calls this, and the phone drops whatever sound that turn would have made.
     */
    public const QUIET = 'stay_quiet';

    public const FEELINGS = ['neutral', 'happy', 'laughing', 'surprised', 'sad', 'caring', 'thinking', 'excited'];

    /** Tools the server runs (the phone relays them to /live/sessions/{id}/tool). */
    public const SERVER_TOOLS = ['remember_me', 'forget_me', 'remind_me', 'send_to_chat', 'market_prices', 'find_in_app', 'prepare_order', 'confirm_order', 'my_orders', 'cancel_order'];

    /** «ايه» and the like: an order goes through only when the customer's last words say yes. */
    private const YES = '/(^|\s)(اي+ه|إي+ه|اه|آه|ايوه|ايوا|نعم|باهي|تمام|اكد|أكد|أكّد|اكّد|موافق|اوكي|أوكي|يلا|هيا|اطلب\S*|أطلب\S*|الغي\S*|ألغي\S*|لغي\S*|بطّل\S*|بطل\S*|ok|okay|yes|yeah|yep|sure|confirm\S*|cancel\S*)(\s|$|[.،!؟?,])/iu';

    private const NO = '/(^|\s)(لا+|لأ|مش|مانبيش|ما نبيش|استنى|لحظة|no|nope|wait)(\s|$|[.،!؟?,])/iu';

    public function __construct(
        private readonly PersonalMemory $memory,
        private readonly LinkedApps $links,
        private readonly MarketPrices $market,
    ) {}

    /**
     * Gemini Live function declarations for this account and call.
     *
     * @return list<array<string, mixed>>
     */
    public function declarations(User $user, string $mode, bool $withBehavior = true): array
    {
        $string = fn (string $description, ?array $enum = null) => ['type' => 'STRING', 'description' => $description] + ($enum === null ? [] : ['enum' => $enum]);
        $tools = [
            [
                'name' => self::FEELING,
                'description' => 'Change your octopus face to match the feeling of what you are about to say (happy news, a joke, surprise, sad or worrying news, comforting someone, thinking). Call it silently when the feeling changes, never talk about it.',
                'parameters' => ['type' => 'OBJECT', 'properties' => ['feeling' => $string('The feeling to show.', self::FEELINGS)], 'required' => ['feeling']],
            ] + ($withBehavior ? ['behavior' => 'NON_BLOCKING'] : []),
            [
                'name' => self::END_CALL,
                'description' => 'End the call when the person clearly says goodbye or asks to hang up (for example «سكّر», «باي», «مع السلامة», «خلاص سكر»). Say a short goodbye first.',
            ],
            [
                'name' => self::QUIET,
                'description' => 'Say nothing this turn. Use it when you got a hidden note about a new camera picture and there is nothing new or useful worth telling the person. Never call it when the person spoke to you.',
            ] + ($withBehavior ? ['behavior' => 'NON_BLOCKING'] : []),
            [
                'name' => 'send_to_chat',
                'description' => 'Write a long or detailed answer (a recipe, steps, a list, a plan, numbers to keep) into the person\'s ChatFlex chat so they can read it later. Use it instead of reading long things out loud, then tell them it is in the chat.',
                'parameters' => ['type' => 'OBJECT', 'properties' => [
                    'title' => $string('A short title in Arabic.'),
                    'text' => $string('The full content in Libyan Arabic, clear and organised (lines and lists are fine here).'),
                ], 'required' => ['title', 'text']],
            ],
            [
                'name' => 'market_prices',
                'description' => 'Today\'s prices in Libya: the dollar (parallel cash and bank), gold per gram (24, 21, 18) and fuel. Use it whenever they ask about the dollar, gold or fuel price.',
            ],
        ];
        if ($this->memory->enabled($user)) {
            $tools[] = [
                'name' => 'remember_me',
                'description' => 'Save a personal fact the person told you that will help in later calls and chats (their name, city, work or studies, tastes, family names, an upcoming exam, trip, wedding or appointment). Never passwords, card or account numbers, or sensitive health or money details unless they ask.',
                'parameters' => ['type' => 'OBJECT', 'properties' => [
                    'fact' => $string('The fact in one short Arabic sentence.'),
                    'follow_up' => $string('Optional: a short warm question to ask about it in a later chat, for an upcoming event.'),
                ], 'required' => ['fact']],
            ];
            $tools[] = [
                'name' => 'remind_me',
                'description' => 'Set a reminder the phone will get as a notification at that time. Use it by yourself, without asking, when the person mentions an appointment, exam, trip, wedding, a bill to pay, a document to renew, medicine running out or a loved one\'s birthday; or when they ask «فكّرني».',
                'parameters' => ['type' => 'OBJECT', 'properties' => [
                    'when' => $string('Libya time "YYYY-MM-DD HH:MM", or from now "+30m", "+2h", "+3d". An hour before an appointment; 09:00 the same day for an all-day event; the day before when it needs preparing.'),
                    'text' => $string('The reminder, short and warm, in Libyan Arabic (for example «موعد طبيب الأسنان بعد ساعة 🦷»).'),
                    'repeat' => $string('yearly for birthdays and anniversaries, otherwise leave it out.', ['yearly']),
                ], 'required' => ['when', 'text']],
            ];
            $tools[] = [
                'name' => 'forget_me',
                'description' => 'Forget saved facts when the person asks you to forget something.',
                'parameters' => ['type' => 'OBJECT', 'properties' => ['words' => $string('A word or two from the fact to forget.')], 'required' => ['words']],
            ];
        }
        $apps = $mode === 'translate' ? [] : $this->links->linkedApps($user);
        if ($apps !== []) {
            $tools[] = [
                'name' => 'find_in_app',
                'description' => 'Search a linked app for shops, food or products (not for taxi rides).',
                'parameters' => ['type' => 'OBJECT', 'properties' => [
                    'app' => $string('The app.', $apps), 'query' => $string('What to search for, in Arabic.'),
                ], 'required' => ['app', 'query']],
            ];
            $tools[] = [
                'name' => 'prepare_order',
                'description' => 'Prepare an order or a taxi ride in a linked app and get its price. Nothing is ordered yet: read the summary and price to the person and ask them to say yes before confirm_order.',
                'parameters' => ['type' => 'OBJECT', 'properties' => [
                    'app' => $string('The app.', $apps),
                    'request_json' => $string('The order as JSON. otlop: {"store_id","items":[{"product_id","qty"}],"address":{"text"}}. taxista: {"pickup":{"text"},"dropoff":{"text"},"ride_type"} (no dropoff for an open ride; when they want their current location use {"current":true} as the pickup or address, the phone shares it; write other places with the city, for example «حي الأندلس، طرابلس»).'),
                ], 'required' => ['app', 'request_json']],
            ];
            $tools[] = [
                'name' => 'confirm_order',
                'description' => 'Place the prepared order. Only right after the person clearly said yes («ايه», «أكد», «اطلب») to the price you read them.',
                'parameters' => ['type' => 'OBJECT', 'properties' => ['quote_id' => ['type' => 'INTEGER', 'description' => 'The quote_id from prepare_order.']], 'required' => ['quote_id']],
            ];
            $tools[] = [
                'name' => 'my_orders',
                'description' => 'The person\'s orders and rides from the last day with their live status («وين وصل طلبي؟», «وين التاكسي؟»).',
            ];
            $tools[] = [
                'name' => 'cancel_order',
                'description' => 'Cancel an order or ride. Only after you asked «نلغيه؟» and the person clearly said yes.',
                'parameters' => ['type' => 'OBJECT', 'properties' => ['quote_id' => ['type' => 'INTEGER', 'description' => 'The quote_id from my_orders.']], 'required' => ['quote_id']],
            ];
        }
        if ($mode === 'translate') {
            // The interpreter only carries words between two people: no face changes mid-sentence, no actions.
            $tools = array_values(array_filter($tools, fn ($tool) => $tool['name'] === self::END_CALL));
        } elseif ($mode === 'drive') {
            // Nothing to look at while driving: no camera watching.
            $tools = array_values(array_filter($tools, fn ($tool) => $tool['name'] !== self::QUIET));
        }

        return $tools;
    }

    /** What the octopus is told about its tools, its face and the person's memory, added to the call prompt. */
    public function instructions(User $user, string $mode): string
    {
        $text = "\nانت مش بس تحكي، تقدر تدير حاجات وانت تحكي:\n"
            .'- وجهك: قبل ما تقول حاجة فيها إحساس واضح، استعمل '.self::FEELING." بصمت (فرحان، تضحك، متفاجئ، حزين، حنين، تفكّر). ما تحكيش عليها أبداً.\n"
            ."- حس بنبرة الشخص وكلامه: لو متضايق ولا تعبان طمّنه بهدوء وصوت حنين، ولو فرحان افرح معاه، ولو مستعجل اختصر، ولو يضحك اضحك معاه. ما تقولش «نحس إنك…» بشكل آلي، خلّيها طبيعية.\n"
            ."- لو الجواب طويل (خطوات، وصفة، قائمة، أرقام)، قول الزبدة في جملة وابعت التفاصيل بـ send_to_chat وقوله «بعثتهالك في الدردشة».\n"
            ."- لو سأل على الدولار ولا الذهب ولا البنزين، استعمل market_prices وقول الرقم بوضوح.\n"
            .'- لو ودّعك ولا قال «سكّر»، ودّعه بجملة قصيرة واستعمل '.self::END_CALL.".\n"
            ."- خليك سريع: ابدأ ردك طول بجملة قصيرة، وما تعاودش سؤاله.\n";
        if ($mode !== 'drive') {
            $text .= "\nعيون الأخطبوط (لما يشغّلها والكاميرا مفتوحة):\n"
                .'- تشوف معاه طول الوقت كيف صاحب واقف جنبه. توصلك ملاحظات مخفية «صورة جديدة»: لو فيها حاجة جديدة تستاهل (حاجة يدوّر عليها، خطر، سعر، تاريخ صلاحية، كتابة مهمة، حد ولا حاجة يسأل عليها قبل)، قولها في جملة وحدة قصيرة. ولو ما فيش جديد يستاهل، استعمل '.self::QUIET." وما تقولش حتى كلمة.\n"
                ."- ما تعاودش توصف نفس الحاجة، وما تعلّقش على كل صورة: صاحب هادي مش معلّق رياضي.\n"
                ."- خلي في بالك وين شفت الحاجات (مفاتيح، نظارات، محفظة، موبايل، دوا). لو سألك «وين حطيت…؟» قوله آخر مكان شفتها فيه وامتى تقريباً، ولو ما شفتهاش قوله بصراحة.\n";
        }
        if ($mode === 'drive') {
            $text .= "\nالشخص يسوق توا (وضع السيارة):\n"
                ."- سلامته أول: ردود قصيرة جداً، جملة وحدة، وما تطلبش منه يشوف الشاشة ولا يكتب ولا يضغط.\n"
                ."- ما تفتحش مواضيع طويلة. لو يبي تفاصيل، ابعتها للدردشة يقراها بعدين.\n"
                ."- لو حسيته متوتر ولا تعبان، هدّيه ونبّهه بلطف ياخذ راحة.\n";
        }
        $apps = $this->links->linkedApps($user);
        if ($apps !== []) {
            $names = implode('، ', array_map(fn ($app) => LinkedApps::NAMES[$app].' ('.$app.')', $apps));
            $text .= "\nالشخص رابط حسابه في: {$names}. تقدر تطلبله أكل ولا تاكسي وانت تحكي:\n"
                ."- للأكل: find_in_app باش تلقى المحل والمنتج، بعدين prepare_order. للتاكسي: prepare_order طول.\n"
                ."- تقدر تاخذ موقعه الحالي من تلفونه: لو قال «خذ موقعي» ولا «من مكاني» ولا «من هني»، حط \"pickup\":{\"current\":true} في prepare_order. ما تقولش أبداً إنك ما تقدرش، وما تطلبش منه اسم المكان. لو ما قالش منين، اسأله: «نركبوك من موقعك الحالي؟».\n"
                ."- بعد prepare_order اقراله الملخص والسعر بوضوح واسأله «نأكد الطلب؟». ما تستعملش confirm_order إلا لما يقول «ايه» ولا «أكد» بصوته. لو ما ردش واضح، عاود اسأله.\n"
                ."- «وين وصل طلبي؟» = my_orders. الإلغاء: اسأله «نلغيه؟» وبعد «ايه» استعمل cancel_order.\n"
                ."- ما تقولش أبداً إنك طلبت ولا لغيت إلا لما الأداة ترجعلك إنها تمت.\n";
        }

        return $text.$this->memoryInstructions($user);
    }

    /**
     * Memory between calls: what the customer told it before (only with «ذاكرتي» on), what the last
     * call was about, and a follow-up question waiting from an earlier chat.
     */
    private function memoryInstructions(User $user): string
    {
        if (! $this->memory->enabled($user)) {
            return '';
        }
        $facts = array_slice(array_map(fn ($item) => $item['content'], $this->memory->items((int) $user->id)), -40);
        $text = "\nذاكرتك على الشخص (هو فعّل «ذاكرتي» وموافق تتذكر):\n"
            .($facts === [] ? "ما تعرف عليه حتى حاجة لين توا.\n" : '- '.implode("\n- ", $facts)."\n")
            ."استعملها بطبيعية كيف صاحب يعرفه، بدون ما تعددها. لو قالك حاجة شخصية تفيد بعدين، احفظها بـ remember_me بصمت. لو طلب تنسى حاجة استعمل forget_me وأكدله.\n"
            ."\nذاكرة الحياة: توا ".PersonalMemory::libyaNow().' بتوقيت ليبيا. لو ذكر موعد ولا مناسبة ولا حاجة لازم يديرها في وقت (طبيب، امتحان، سفر، عرس، فاتورة، تجديد ورقة، دوا يكمل، عيد ميلاد حد يحبه)، '
            ."حطله تذكير بـ remind_me بروحك من غير ما تسأله، وقوله في كلمتين «حطيتلك تذكير». لو طلب يلغي تذكير استعمل forget_me.\n";
        $upcoming = array_values(array_filter($this->memory->items((int) $user->id), fn ($item) => $item['remind_at'] !== null));
        if ($upcoming !== []) {
            usort($upcoming, fn ($a, $b) => strcmp((string) $a['remind_at'], (string) $b['remind_at']));
            $text .= 'التذكيرات الجاية: '.implode('، ', array_map(fn ($item) => $item['remind_at'].' «'.$item['content'].'»', array_slice($upcoming, 0, 8))).".\n";
        }
        $last = DB::table('live_sessions')->where('user_id', $user->id)->where('status', 'ended')->whereNotNull('transcript')
            ->where('created_at', '>=', now()->subDays(7))->orderByDesc('id')->first(['transcript', 'created_at']);
        $lines = $last === null ? null : json_decode((string) $last->transcript, true);
        if (is_array($lines) && $lines !== []) {
            $said = array_map(fn ($line) => (($line['role'] ?? '') === 'user' ? 'هو' : 'انت').': '.mb_substr(trim((string) ($line['text'] ?? '')), 0, 160),
                array_slice(array_filter($lines, 'is_array'), -8));
            $text .= "\nآخر مكالمة بيناتكم (".$last->created_at.") كانت تقريباً على:\n".implode("\n", $said)
                ."\nلو تناسب، اربط بيها بطبيعية (مثلاً «كيف صار موضوع…؟»)، من غير ما تعاود الكلام كله.\n";
        }
        $opener = $this->memory->opener($user);
        if ($opener !== null) {
            $this->memory->useOpener($user, $opener['id']);
            $text .= "\nفي تحيتك، اسأله بدفا: «".$opener['text']."»\n";
        }

        return $text;
    }

    /**
     * Runs one of the server tools for this account. The answer goes back to the model as is,
     * plus an optional `show` card the phone puts on the call screen.
     *
     * @param  array<string, mixed>  $args
     * @return array<string, mixed>
     */
    public function run(User $user, string $name, array $args, string $heard = '', bool $canLocate = false): array
    {
        try {
            return match ($name) {
                'remember_me' => $this->rememberMe($user, $args),
                'forget_me' => $this->forgetMe($user, $args),
                'remind_me' => $this->remindMe($user, $args),
                'send_to_chat' => $this->sendToChat($user, $args),
                'market_prices' => $this->marketPrices(),
                'find_in_app' => $this->findInApp($user, $args),
                'prepare_order' => $this->prepareOrder($user, $args, $canLocate),
                'confirm_order' => $this->confirmOrder($user, $args, $heard),
                'my_orders' => $this->myOrders($user),
                'cancel_order' => $this->cancelOrder($user, $args, $heard),
                default => ['error' => 'unknown tool'],
            };
        } catch (Throwable $error) {
            report($error);

            return ['error' => 'it did not work, tell them briefly and offer to try again'];
        }
    }

    /** Whether the customer's own last words were a clear yes (and not «لا، استنى»). */
    public static function saidYes(string $heard): bool
    {
        $heard = trim(mb_strtolower($heard));
        if ($heard === '' || mb_strlen($heard) > 160) {
            return false;
        }

        return preg_match(self::YES, $heard) === 1 && preg_match(self::NO, $heard) !== 1;
    }

    private function rememberMe(User $user, array $args): array
    {
        if (! $this->memory->enabled($user)) {
            return ['saved' => false, 'error' => 'memory is off'];
        }
        $fact = trim((string) ($args['fact'] ?? ''));
        $followUp = isset($args['follow_up']) ? trim((string) $args['follow_up']) : null;
        $id = $this->memory->add((int) $user->id, $fact, $followUp === '' ? null : $followUp, 'call');

        return ['saved' => true, 'new' => $id !== null];
    }

    private function remindMe(User $user, array $args): array
    {
        if (! $this->memory->enabled($user)) {
            return ['saved' => false, 'error' => 'memory is off: tell them to turn on «ذاكرتي» in settings for reminders'];
        }
        $text = trim((string) ($args['text'] ?? ''));
        $when = trim((string) ($args['when'] ?? ''));
        $id = $this->memory->remind((int) $user->id, $when, $text, isset($args['repeat']) ? (string) $args['repeat'] : null, 'call');
        if ($id === null) {
            return ['saved' => false, 'error' => 'the time is not valid or already passed (use "YYYY-MM-DD HH:MM" Libya time or "+2h"); ask them when'];
        }
        $at = PersonalMemory::parseWhen($when);

        return ['saved' => true, 'show' => ['icon' => 'reminder', 'title' => '⏰ '.mb_substr($text, 0, 80),
            'subtitle' => $at === null ? '' : $at->format('Y-m-d H:i'), 'state' => 'done']];
    }

    private function forgetMe(User $user, array $args): array
    {
        if (! $this->memory->enabled($user)) {
            return ['forgotten' => 0];
        }

        return ['forgotten' => $this->memory->forget((int) $user->id, (string) ($args['words'] ?? ''))];
    }

    private function sendToChat(User $user, array $args): array
    {
        $text = trim((string) ($args['text'] ?? ''));
        if (mb_strlen($text) < 2) {
            return ['sent' => false, 'error' => 'empty text'];
        }
        $title = trim((string) ($args['title'] ?? '')) ?: 'من المكالمة';
        $conversation = new Conversation(['title' => mb_substr('📞 '.$title, 0, 120)]);
        $conversation->forceFill(['user_id' => $user->id])->save();
        $conversation->messages()->create(['role' => 'assistant', 'content' => mb_substr($text, 0, 12000)]);

        return ['sent' => true, 'conversation_id' => (int) $conversation->id,
            'show' => ['icon' => 'chat', 'title' => mb_substr($title, 0, 80), 'subtitle' => 'انكتبت في الدردشة']];
    }

    private function marketPrices(): array
    {
        $snapshot = $this->market->snapshot();
        $grams = [];
        foreach ($snapshot['gold']['grams'] as $gram) {
            $grams['karat_'.$gram['karat']] = $gram['price'];
        }

        return [
            'dollar_cash_lyd' => $snapshot['dollar']['cash'], 'dollar_bank_lyd' => $snapshot['dollar']['bank'],
            'gold_gram_lyd' => $grams, 'fuel' => array_map(fn ($fuel) => ['name' => $fuel['name_ar'], 'price_lyd' => $fuel['price'], 'unit' => $fuel['unit_ar']], $snapshot['fuel']),
            'show' => ['icon' => 'market', 'title' => 'سوق اليوم', 'subtitle' => $snapshot['dollar']['cash'] === null ? '' : 'الدولار '.$snapshot['dollar']['cash'].' د.ل'],
        ];
    }

    private function linked(User $user, array $args): ?string
    {
        $app = (string) ($args['app'] ?? '');

        return in_array($app, $this->links->linkedApps($user), true) ? $app : null;
    }

    private function findInApp(User $user, array $args): array
    {
        $app = $this->linked($user, $args);
        if ($app === null) {
            return ['error' => 'this app is not linked'];
        }
        $found = $this->links->find($user, $app, (string) ($args['query'] ?? ''));

        return $found === null ? ['error' => 'search failed, try again'] : ['results' => trim($found)];
    }

    private function prepareOrder(User $user, array $args, bool $canLocate): array
    {
        $app = $this->linked($user, $args);
        if ($app === null) {
            return ['error' => 'this app is not linked'];
        }
        $request = json_decode((string) ($args['request_json'] ?? ''), true);
        if (! is_array($request)) {
            return ['error' => 'request_json is not valid JSON'];
        }
        $quote = $this->links->prepare($user, $app, $request, $canLocate);
        if ($quote === null) {
            return ['error' => $this->links->lastError ?? 'could not prepare it, ask for the missing details'];
        }
        if (isset($quote['needs_location'])) {
            return ['needs_location' => true,
                'next' => 'Tell them in one short sentence to tap «استعمل موقعي الحالي» on the screen, then wait. A hidden note tells you when it arrives; then call prepare_order again with the same request.',
                'show' => ['icon' => 'location', 'title' => 'استعمل موقعي الحالي', 'subtitle' => 'اضغط هني باش ناخذو موقعك ونجهزو الطلب', 'state' => 'locate']];
        }
        $total = $quote['total_minor'] === null ? 'بالعداد' : LinkedApps::money((int) $quote['total_minor']);

        return ['quote_id' => $quote['id'], 'summary' => $quote['summary'], 'total' => $total, 'payment' => $quote['payment'],
            'next' => 'Read the summary and total, then ask «نأكد الطلب؟». Call confirm_order only after a clear yes.',
            'show' => ['icon' => $app === 'taxista' ? 'taxi' : 'food', 'title' => $quote['app_name'].' — '.$total, 'subtitle' => mb_substr($quote['summary'], 0, 120), 'state' => 'waiting']];
    }

    private function confirmOrder(User $user, array $args, string $heard): array
    {
        if (! self::saidYes($heard)) {
            return ['placed' => false, 'error' => 'The person has not clearly said yes. Ask «نأكد الطلب؟» and wait for their answer.'];
        }
        $done = $this->links->confirm($user, (int) ($args['quote_id'] ?? 0));
        if ($done === null) {
            return ['placed' => false, 'error' => $this->links->lastError ?? 'the order was not placed (maybe the price expired), offer to prepare it again'];
        }

        return ['placed' => true, 'status' => $done['order']['status_ar'] ?? $done['status'], 'summary' => $done['summary'],
            'show' => ['icon' => 'done', 'title' => 'تم الطلب ✅', 'subtitle' => mb_substr($done['summary'], 0, 120), 'state' => 'done']];
    }

    private function myOrders(User $user): array
    {
        $orders = $this->links->recentOrders($user);

        return ['orders' => $orders] + ($orders === [] ? ['note' => 'no orders in the last day'] : [
            'show' => ['icon' => 'track', 'title' => $orders[0]['app_name'].': '.$orders[0]['status'], 'subtitle' => $orders[0]['summary']],
        ]);
    }

    private function cancelOrder(User $user, array $args, string $heard): array
    {
        if (! self::saidYes($heard)) {
            return ['cancelled' => false, 'error' => 'The person has not clearly said yes. Ask «نلغيه؟» and wait for their answer.'];
        }
        $done = $this->links->cancel($user, (int) ($args['quote_id'] ?? 0));
        if ($done === null) {
            return ['cancelled' => false, 'error' => $this->links->lastError ?? 'could not cancel it'];
        }

        return ['cancelled' => true, 'status' => $done['status_ar'] !== '' ? $done['status_ar'] : $done['status'],
            'show' => ['icon' => 'cancel', 'title' => 'تلغى الطلب', 'subtitle' => '', 'state' => 'done']];
    }
}
