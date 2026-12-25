<?php

namespace App\Domains\Ai\Search;

use App\Domains\Ai\ReplyLanguage;
use App\Domains\NanoLibo\Fal;
use App\Domains\NanoLibo\Versions;
use App\Domains\Safety\ContentSafety;
use App\Models\Conversation;
use App\Models\Message;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Sleep;
use Illuminate\Support\Str;
use Throwable;

/**
 * «اصنع لي صورة» and friends. The assistant ends its reply with one marker line:
 *
 *  - [[DRAW]] description          one picture
 *  - [[DRAW4]] description         four small options to pick from
 *  - [[EDIT]] full new description the last picture again, changed (same seed, so it stays close)
 *  - [[AD]] square|story | headline | line | background   a shop ad; the app writes the Arabic on it
 *  - [[RESTYLE]] style             the photo the customer just sent, redrawn in that style
 *
 * The saved reply keeps a [[DRAW:…]] job; the app asks draw() for it while the customer plays
 * snake, and the job is replaced by the pictures and a hidden [[DREW:seed:description]] note
 * that lets a later «عدّلها» start from the same picture.
 */
final class ImageMaker
{
    public const PENDING = '/\n*\[\[DRAW:([A-Za-z0-9_\-]{1,4000})\]\]/u';

    private const DREW = '/\[\[DREW:(\d{1,7}):([^\]\n]{1,2000})\]\]/u';

    private const REFERENCE = '/\b(reference (photo|image|picture)|same(\s+[a-z-]+){0,3}\s+(man|woman|person|boy|girl|guy|lady|child|kid|face|people|couple)|(face|head)s? (unchanged|identical)|from the (photo|picture) (he|she|they) sent|keep (his|her|their) (face|head))\b/i';

    /** The customer points back at the person in a photo they sent («نفس الراجل», «صورتي», «وجهي»). */
    private const ASKED_SAME = '/(نفس\s*(ال)?(راجل|رجل|شخص|بنت|طفل|ولد|مرا|امرأة|وجه|واحد|صورة|ملامح)|بنفس\s*(ال)?(وجه|ملامح|شكل)|صورتي|وجهي|حوّلني|هو نفسه|هي نفسها)/u';

    /** The customer asks to change the picture they attached («عدّل الصورة هذي», «خلي لونه أزرق»). */
    private const ASKED_CHANGE = '/(?<!\p{L})(و|ف)?(عدّ?ل|غيّ?ر|بدّ?ل(?!ة)|حوّ?ل|لوّن|خلّ?ي|شيل|نحّ?ي|امسح|زيد|حطّ?|حسّ?ن|صلّ?ح)/u';

    /** …but «ارسملي زي هذي» wants a new picture. */
    private const ASKED_NEW = '/(?<!\p{L})(و|ف)?(ارسم|أرسم|اصنع|صمّ?م)/u';

    private const MARKERS = ['[[DRAW4]]', '[[DRAW]]', '[[EDIT]]', '[[AD]]', '[[RESTYLE]]'];

    public const FAILED = "\n\n(ما قدرتش نرسمها توا 🙏 جرّب بعد شوية.)";

    /** Why the last drawn picture was thrown away by the content check (App Store 1.2), if it was. */
    private ?string $lastBlocked = null;

    /** @var list<array{name: string, provider: string}> the pictures the last finish() kept, and who drew each */
    public array $drawn = [];

    private const SIZES = ['square' => [1024, 1024], 'story' => [576, 1024]];

    /** A picture made better after it was drawn («حسّن الدقة», «فرّغ الخلفية», «4 اختيارات ثانية»). */
    public const ACTIONS = ['hd', 'bg', 'more'];

    /** Hard pictures (people, faces, hands, writing, photo-real) go to the strongest model when the picture is paid. */
    private const HARD = '/\b(man|woman|men|women|person|people|boy|girl|child|children|kid|kids|baby|face|faces|portrait|selfie|family|couple|doctor|teacher|bride|groom|hands?|crowd|photo-?realistic|realistic photo|dslr|text|sign|logo|poster|menu|label)\b/i';

    /** Style words: the picture is not meant to look like a photo. */
    private const STYLED = '/\b(cartoon|anime|illustration|drawing|sketch|painting|watercolou?r|oil paint|pixel|3d render|clay|vector|flat design|comic|line art|logo|icon|emoji|sticker)\b/i';

    /** English for Libyan things the drawing model would otherwise get wrong. */
    private const LIBYAN = 'Libyan things, described in English for the picture: شاهي = Libyan red tea poured from high into small glasses with thick foam, peanuts on the side; '
        .'بازين = barley dough dome in red tomato-lamb sauce with eggs and potatoes, eaten by hand from one big plate; كسكسي = couscous with lamb and chickpeas; '
        .'سفنز = round fried dough rings; عصبان = stuffed lamb sausage; مبكبكة = pasta in spicy red sauce; '
        .'جرد = long white wool wrap over the shoulder; كبوس = red felt cap; فرملة = embroidered vest; رداء = women\'s silk wrap with gold; '
        .'سوق الجمعة / المدينة القديمة = whitewashed old Tripoli medina alleys, arches, blue doors; قلعة طرابلس الحمراء = the Red Castle (Assaraya al-Hamra) of Tripoli by the sea; '
        .'لبدة = Leptis Magna Roman ruins; غدامس = Ghadames old mud-brick town with white roofs; أكاكوس = Acacus desert rock arches; '
        .'بنغازي = Benghazi corniche and lighthouse. Faces and streets look North African and Mediterranean, never Gulf or Egyptian.';

    public static function instruction(): string
    {
        return "\nالرسم: أنت فعلا تقدر ترسم وتصمم صور. لو الشخص طلب تصنعله أو ترسمله صورة (مش صورة حقيقية من النت)، قوله جملة قصيرة إنك قاعد ترسم، وفي آخر ردك سطر وحده واحد فقط من هذول:\n"
            ."[[DRAW]] وصف الصورة بالإنجليزي بالتفصيل (الشي، الألوان، الستايل، الإضاءة، الزاوية)\n"
            ."[[DRAW4]] نفس الشي لكن لما يطلب اختيارات أو أكثر من شكل\n"
            ."[[EDIT]] لما يطلب تعديل آخر صورة رسمتها (مثلا «خليها في الليل»): اكتب الوصف الإنجليزي القديم كامل (تلقاه في «[ملاحظة: وصف الصورة اللي رسمتها قبل: …]») مع التعديل\n"
            ."[[AD]] square أو story | العنوان بالعربي (قصير) | سطر ثاني بالعربي (سعر، تخفيض، رقم) | وصف الخلفية بالإنجليزي بدون كتابة: لما يطلب إعلان أو تصميم لمحل أو منتج (story لما يقول ستوري)\n"
            ."[[RESTYLE]] الستايل بالإنجليزي: لما يبعت صورته ويطلب يحولها (كرتون، لوحة، صورة رسمية للسيرة الذاتية، أنمي)، أو يطلب تفريغ منتج أو تغيير خلفية صورته (مثلا: product cut out on a pure white studio background with a soft shadow)\n"
            ."كتابة عربي داخل الصورة (لافتة، اسم محل، اسم دكتور): ما تحطهاش في الوصف الإنجليزي، حطها في آخر السطر بعد | (مثلا: [[DRAW]] dentist clinic with a blank sign on the wall | مصحة التوفيق | الدكتور عثمان القلال)، والتطبيق يكتبها بخط عربي صحيح فوق الصورة.\n"
            ."لما ترسم نفس الشخص من صورته: اوصف بس اللي باين في صورته، وما تزيدش حاجة مش فيها (نظارة، شنب، قبعة)، وما تكتبش «if present».\n"
            .'كل صورة جديدة لازم سطر [[DRAW]] جديد: ما تكتبش رابط صورة ولا ![…](…) من عندك أبدا، الصورة تطلع وحدها من السطر.'."\n"
            .self::LIBYAN."\n";
    }

    /**
     * Turns the marker line into a [[DRAW:job]] the app draws from.
     *
     * @param  callable(): ?string  $photo  saves the photo sent with this message and gives its picture name
     */
    /** Our own picture and file links, as the model may copy them from earlier replies. */
    private const OWN_PICTURE = '/!\[[^\]\n]*\]\(https?:\/\/[^)\s]*\/api\/v1\/pictures\/[^)\s]*\)/u';

    private const OWN_FILE = '/\[([^\]\n]*?)\.(pdf|pptx|docx|xlsx)\]\(https?:\/\/[^)\s]*\/api\/v1\/files\/[^)\s]*\)/u';

    private const OWN_PAGE = '/\[[^\]\n]*\]\(https?:\/\/[^)\s]*\/api\/v1\/files\/[^)\s]*\)/u';

    /**
     * An earlier reply as the model sees it in the history: pictures and files become plain notes,
     * so it never copies a finished-looking picture link instead of asking for a new drawing.
     */
    public static function forHistory(string $content): string
    {
        $content = (string) preg_replace(self::OWN_PICTURE, '', $content);
        $content = (string) preg_replace(self::DREW, '[ملاحظة: وصف الصورة اللي رسمتها قبل: $2]', $content);
        $content = (string) preg_replace(self::PENDING, "\n(قاعد نرسم)", $content);
        $content = (string) preg_replace(self::OWN_FILE, '(صنعت ملف $2: $1)', $content);
        $content = (string) preg_replace(self::OWN_PAGE, '(صنعت صفحة)', $content);

        return trim($content);
    }

    public function extract(string $reply, int $conversationId, callable $photo, string $asked = '', bool $attached = false): string
    {
        $job = null;
        $kept = [];
        // A reply that only looks finished (a picture link it made up, a copied [[DREW:…]] note,
        // a file link) becomes a real job instead of a broken picture.
        $reply = (string) preg_replace(self::OWN_PICTURE, '', $reply);
        $reply = (string) preg_replace('/^\s*\[\[DREW:\d{0,7}:?([^\]\n]{1,3000})\]\]\s*$/mu', '[[DRAW]] $1', $reply);
        // The history note copied back as if it were the answer (old and new wording): draw it for real.
        $reply = (string) preg_replace('/^.*?(?:\(رسمت صورة:|\[ملاحظة: وصف الصورة اللي رسمتها قبل:)\s*([^\n]{1,3000}?)[)\]]?\s*$/mu', '[[DRAW]] $1', $reply);
        // Whatever is left of such a note (cut over several lines) is never shown as text.
        $reply = (string) preg_replace('/(?:\(رسمت صورة:|\[ملاحظة: وصف الصورة اللي رسمتها قبل:)[^\n]*/u', '', $reply);
        $reply = (string) preg_replace_callback(self::OWN_FILE, fn ($m) => "\n[[MAKE]] {$m[2]} | {$m[1]} | {$m[1]}\n", $reply);
        foreach (preg_split('/\R/u', $reply) ?: [] as $line) {
            $trimmed = ltrim($line);
            $marker = null;
            foreach (self::MARKERS as $candidate) {
                if (str_starts_with($trimmed, $candidate)) {
                    $marker = $candidate;
                    break;
                }
            }
            if ($marker === null) {
                $kept[] = $line;

                continue;
            }
            $words = trim(str_replace(['[', ']'], ' ', mb_substr($trimmed, mb_strlen($marker))), " :：-\t");
            // «the same man from the reference photo»: redraw the photo the customer sent, not a stranger.
            if (in_array($marker, ['[[DRAW]]', '[[EDIT]]'], true)
                && (preg_match(self::REFERENCE, $words) === 1 || preg_match(self::ASKED_SAME, $asked) === 1)) {
                $marker = '[[RESTYLE]]';
            }
            // «عدّل الصورة هذي» with a photo attached: change that photo, not a new picture that looks like it.
            if ($attached && ($marker === '[[EDIT]]' || ($marker === '[[DRAW]]'
                && preg_match(self::ASKED_CHANGE, $asked) === 1 && preg_match(self::ASKED_NEW, $asked) !== 1))) {
                $marker = '[[RESTYLE]]';
            }
            if ($job === null && $words !== '') {
                $job = $this->job($marker, $words, $conversationId, $photo, $asked);
                $jobMarker = $marker;
            }
        }
        $text = trim(implode("\n", $kept));
        if ($job === null) {
            return $text;
        }
        // App Store 1.2: nothing sexual, suggestive, gory or hateful is drawn, and a customer's photo
        // is never undressed or turned into anyone in a revealing or intimate way.
        $refusal = $this->refusal($job, $jobMarker ?? '', $asked, $conversationId);
        if ($refusal !== null) {
            return ($text === '' ? '' : $text."\n\n").$refusal;
        }
        if (ReplyLanguage::isEnglish($asked)) {
            // Only for the language of a refusal, if the finished picture is blocked.
            $job['asked'] = mb_substr($asked, 0, 200);
        }

        return ($text === '' ? '🎨' : $text).self::pending($job);
    }

    /**
     * The customer's words to show instead of drawing, or null when the picture may be drawn.
     *
     * @param  array<string, mixed>  $job
     */
    private function refusal(array $job, string $marker, string $asked, int $conversationId): ?string
    {
        $editsPhoto = $marker === '[[RESTYLE]]' || $marker === '[[EDIT]]';
        $scope = $editsPhoto ? 'photo_edit' : 'image';
        $safety = app(ContentSafety::class);
        $category = ContentSafety::local((string) $job['p'], $scope)
            ?? ContentSafety::local((string) ($job['o'] ?? ''), $scope)
            ?? ContentSafety::local($asked, $scope)
            ?? $safety->text(trim($asked."\n".$job['p']), $scope);
        if ($category === null && $marker === '[[RESTYLE]]' && isset($job['src'])
            && config('chatflex.safety.photo_edits_need_check', true) && ! ContentSafety::imageCheckAvailable()) {
            // A customer's photo is only redrawn when the result can be looked at before it is shown.
            return '(تحويل صور الناس متوقف مؤقتًا. نقدر نرسملك صورة جديدة من وصفك 🎨)';
        }
        if ($category === null) {
            return null;
        }
        $safety->record(Conversation::whereKey($conversationId)->value('user_id'), 'draw_prompt', $category, mb_substr($asked !== '' ? $asked : (string) $job['p'], 0, 300));

        return ContentSafety::message($editsPhoto && $category !== 'sexual_minors' ? 'photo_edit' : $category, $asked);
    }

    /**
     * The [[DRAW:…]] marker the app waits on (a picture, or a file from FileMaker).
     *
     * @param  array<string, mixed>  $job
     */
    public static function pending(array $job): string
    {
        return "\n\n[[DRAW:".rtrim(strtr(base64_encode((string) json_encode($job, JSON_UNESCAPED_UNICODE)), '+/', '-_'), '=').']]';
    }

    /**
     * @return array<string, mixed>|null
     */
    private function job(string $marker, string $words, int $conversationId, callable $photo, string $asked = ''): ?array
    {
        $seed = random_int(1, 999999);
        [$width, $height] = self::SIZES['square'];
        $job = ['n' => 1];
        // «… | مصحة التوفيق | الدكتور عثمان القلال»: drawing models garble Arabic letters, so the words
        // are kept apart and the app writes them over the picture in a real Arabic font.
        if ($marker !== '[[AD]]' && str_contains($words, '|')) {
            $parts = array_values(array_filter(array_map('trim', explode('|', $words)), fn ($part) => $part !== ''));
            $words = ($parts[0] ?? '').', no text, no letters, no writing on signs or walls';
            if (isset($parts[1])) {
                $job['ad'] = ['h' => mb_substr($parts[1], 0, 60), 's' => mb_substr($parts[2] ?? '', 0, 80)];
            }
        }
        if ($marker === '[[DRAW4]]') {
            $job['n'] = 4;
        } elseif ($marker === '[[EDIT]]') {
            $last = Message::where('conversation_id', $conversationId)->where('role', 'assistant')
                ->where('content', 'like', '%[[DREW:%')->latest('id')->value('content');
            if (is_string($last) && preg_match(self::DREW, $last, $match) === 1) {
                $seed = (int) $match[1];
                // «كبّر اللحية»: change the picture itself instead of drawing a new one from scratch.
                $picture = self::pictureIn($last);
                if ($picture !== null && self::canRestyle()) {
                    $job['src'] = $picture;
                    $job['o'] = mb_substr($words, 0, 1200);
                    $words = 'Edit this picture. Keep the same scene, composition, people, colours and style, and change only what is needed so it matches: '.$words;
                }
            }
        } elseif ($marker === '[[AD]]') {
            $parts = array_map('trim', explode('|', $words));
            if (count($parts) < 4) {
                return null;
            }
            [$width, $height] = self::SIZES[strtolower($parts[0])] ?? self::SIZES['square'];
            $job['ad'] = ['h' => mb_substr($parts[1], 0, 60), 's' => mb_substr($parts[2], 0, 80)];
            $words = $parts[3].', advertising background, clean empty space for text at the bottom, no text, no letters, no logos';
        } elseif ($marker === '[[RESTYLE]]') {
            $source = $photo();
            if ($source === null && $marker === '[[RESTYLE]]' && preg_match(self::REFERENCE, $words) !== 1 && preg_match(self::ASKED_SAME, $asked) !== 1) {
                return null;
            }
            if ($source !== null) {
                $job['src'] = $source;
            }
            $words = $source === null || preg_match(self::REFERENCE, $words) === 1 ? $words
                : 'Redraw this exact person or photo as: '.$words.'. Keep the face, pose and identity.';
            if ($source !== null) {
                // The prompt writer sometimes adds «glasses if present»: only what is in the photo.
                $words = (string) preg_replace('/,?\s*(wearing\s+)?[a-z ]{0,30}\bif (present|any|visible)\b/i', '', $words)
                    .'. Do not add glasses, hats, jewellery or any feature that is not in the reference photo.';
            }
        }

        return $job + ['p' => mb_substr($words, 0, 1200), 'seed' => $seed, 'w' => $width, 'h' => $height];
    }

    /** @return array<string, mixed>|null */
    public static function decode(string $encoded): ?array
    {
        $job = json_decode((string) base64_decode(strtr($encoded, '-_', '+/'), true), true);

        return is_array($job) && is_string($job['p'] ?? null) ? $job : null;
    }

    /**
     * Takes one picture from this person's allowance: today's free pictures first, then the
     * pictures of their plans (earliest-ending first). The owner has no limit.
     *
     * @return 'free'|'plan'|null null when nothing is left
     */
    public function take(int $userId, bool $isAdmin): ?string
    {
        if ($isAdmin) {
            return 'free';
        }
        $key = 'draw:'.$userId.':'.now('UTC')->format('Y-m-d');
        Cache::add($key, 0, now()->addDays(2));
        if (Cache::increment($key) <= (int) config('chatflex.images.daily_per_user')) {
            return 'free';
        }
        Cache::decrement($key);
        $subscriptions = DB::table('subscriptions')->where('user_id', $userId)->where('ends_at', '>', now())
            ->where('images_remaining', '>', 0)->orderBy('ends_at')->pluck('id');
        foreach ($subscriptions as $id) {
            if (DB::table('subscriptions')->where('id', $id)->where('images_remaining', '>', 0)->decrement('images_remaining', 1, ['updated_at' => now()]) === 1) {
                return 'plan';
            }
        }

        return null;
    }

    /** Gives back a picture that could not be drawn. */
    public function giveBack(int $userId, string $from): void
    {
        if ($from === 'free') {
            Cache::decrement('draw:'.$userId.':'.now('UTC')->format('Y-m-d'));

            return;
        }
        $id = DB::table('subscriptions')->where('user_id', $userId)->where('ends_at', '>', now())
            ->whereColumn('images_remaining', '<', 'images_granted')->orderBy('ends_at')->value('id');
        if ($id !== null) {
            DB::table('subscriptions')->where('id', $id)->increment('images_remaining', 1, ['updated_at' => now()]);
        }
    }

    /** Four options need more than the free per-server allowance. */
    public static function canDrawMany(): bool
    {
        return self::canRestyle() || self::nanoLiboFalReady();
    }

    /** fal can draw with our own approved version. */
    public static function nanoLiboFalReady(): bool
    {
        return Fal::ready() && Versions::current() !== null;
    }

    /** «نانو ليبو», our own picture model, is set up. */
    public static function nanoLiboReady(): bool
    {
        return trim((string) config('chatflex.images.nano_libo.url', '')) !== '';
    }

    /** Cloudflare Workers AI is set up (account and token). */
    public static function cloudflareReady(): bool
    {
        return trim((string) config('chatflex.images.cloudflare.account_id', '')) !== ''
            && trim((string) config('chatflex.images.cloudflare.token', '')) !== '';
    }

    /**
     * Cloudflare's free allowance resets at 00:00 UTC, so its count and its stop are kept per UTC day.
     *
     * @return array{today: int, daily_limit: int, stopped: bool}
     */
    public static function cloudflareToday(): array
    {
        return [
            'today' => (int) Cache::get(self::cloudflareKey('count'), 0),
            'daily_limit' => (int) config('chatflex.images.cloudflare.daily_limit', 90),
            'stopped' => Cache::has(self::cloudflareKey('stopped')) || Cache::has('cloudflare-draw:busy'),
        ];
    }

    private static function cloudflareKey(string $what): string
    {
        return 'cloudflare-draw:'.$what.':'.now('UTC')->format('Y-m-d');
    }

    /** Redrawing someone's photo needs a model that reads pictures. */
    public static function canRestyle(): bool
    {
        return self::nanoLiboReady() || self::cloudflareReady() || config('chatflex.images.gemini') || trim((string) config('chatflex.images.pollinations_key', '')) !== '';
    }

    /**
     * Draws the job; returns the reply text that replaces it.
     *
     * @param  array<string, mixed>  $job
     * @param  bool  $paid  a plan picture or the owner's: may use Nano Banana, which Google bills per picture
     */
    public function finish(array $job, string $url, ?int $userId = null, bool $paid = false): string
    {
        $prompt = (string) $job['p'];
        $seed = (int) ($job['seed'] ?? random_int(1, 999999));
        if (($job['act'] ?? null) === 'hd' && is_string($job['src'] ?? null)) {
            $name = $this->sharper((string) $job['src'], $userId);

            return $name === null ? self::FAILED
                : "\n\n![بدقة أعلى](".$url.$name.')'."\n[[DREW:".$seed.':'.str_replace([']', "\n"], ' ', (string) ($job['o'] ?? '')).']]';
        }
        if (isset($job['src']) && ! self::canRestyle()) {
            return "\n\n(تحويل الصور يحتاج تفعيل خدمة الرسم المدفوعة أو مفتاح Pollinations، قول لصاحب ChatFlex 🙏)";
        }
        $count = ($job['n'] ?? 1) === 4 && self::canDrawMany() ? 4 : 1;
        $size = $count === 4 ? [768, 768] : [(int) ($job['w'] ?? 768), (int) ($job['h'] ?? 768)];
        $source = isset($job['src']) && is_string($job['src']) ? $job['src'] : null;
        $names = [];
        $this->drawn = [];
        $started = microtime(true);
        $this->lastBlocked = null;
        for ($i = 0; $i < $count && microtime(true) - $started < 75; $i++) {
            $name = $this->draw($prompt, $seed + $i, $size, $source, $userId, $paid);
            if ($name !== null) {
                $names[] = $name;
            }
        }
        if ($names === [] && $this->lastBlocked !== null) {
            return "\n\n".ContentSafety::message($source !== null && $this->lastBlocked !== 'sexual_minors' ? 'photo_edit' : $this->lastBlocked, (string) ($job['asked'] ?? ''));
        }
        if ($names === []) {
            return $source !== null ? "\n\n(ما قدرتش نرسمها من صورتك توا 🙏 الرسّام كان نايم وقاعد يصحى، قول «عاود» بعد دقيقة.)" : self::FAILED;
        }
        $title = isset($job['ad']) ? 'AD::'.str_replace(['::', ']', "\n"], ' ', $job['ad']['h']).'::'.str_replace(['::', ']', "\n"], ' ', $job['ad']['s'])
            : match ($job['act'] ?? null) {
                'hd' => 'بدقة أعلى',
                'bg' => 'بدون خلفية',
                default => 'صورة من ChatFlex',
            };
        $pictures = implode('', array_map(fn ($name) => "\n\n![".$title.']('.$url.$name.')', $names));
        $note = ($job['n'] ?? 1) === 4 && $count === 1 ? "\n\n(رسمتلك وحدة؛ الأربع اختيارات تحتاج تفعيل الرسم الكامل.)" : '';

        // An improved picture remembers the description it was drawn from, so «4 اختيارات» and «عدّلها» still work.
        $remembered = is_string($job['o'] ?? null) && $job['o'] !== '' ? (string) $job['o'] : $prompt;

        return $pictures.$note."\n[[DREW:".$seed.':'.str_replace([']', "\n"], ' ', $remembered).']]';
    }

    /**
     * Makes one picture and keeps it; returns its file name under generated/.
     *
     * «نانو ليبو» draws first: on our own GPU, else on fal with the last approved version (up to a
     * daily ceiling). Then Cloudflare Workers AI (free up to its daily limit). Nano Banana (Gemini,
     * billed per picture) only draws paid pictures: first for the hard ones (a customer's photo,
     * people, writing), otherwise only when the others fail. Pollinations (free) is the last resort.
     *
     * @param  array{0: int, 1: int}  $size
     */
    public function draw(string $prompt, int $seed, array $size = [768, 768], ?string $source = null, ?int $userId = null, bool $paid = false): ?string
    {
        // The strongest model first for a paid picture that is hard to get right: a customer's photo,
        // people and faces, hands, writing. Easy pictures (food, places, things) stay on our own Nano Libo.
        $order = $paid && ($source !== null || self::hard($prompt)) ? ['gemini', 'nano_libo', 'nano_libo_fal', 'cloudflare', 'pollinations']
            : ['nano_libo', 'nano_libo_fal', 'cloudflare', 'gemini', 'pollinations'];
        // Free Pollinations ignores the photo (its photo model needs a key) and would draw a stranger.
        if ($source !== null && trim((string) config('chatflex.images.pollinations_key', '')) === '') {
            $order = array_values(array_diff($order, ['pollinations']));
        }
        foreach ($order as $provider) {
            $image = match ($provider) {
                'nano_libo' => $this->nanoLiboWaking(self::polish($prompt), $seed, $size, $source),
                'nano_libo_fal' => $source === null ? $this->nanoLiboFal(self::polish($prompt), $seed, $size) : null,
                'cloudflare' => $this->cloudflare(self::polish($prompt), $seed, $size, $source),
                'gemini' => config('chatflex.images.gemini') && $paid && self::geminiBudgetLeft() ? $this->gemini($prompt, $source, $size) : null,
                default => $this->pollinations(self::polish($prompt), $seed, $size, $source),
            };
            if ($image === null) {
                continue;
            }
            // Every picture is looked at before anyone sees it; a bad one is thrown away, never kept.
            if (ContentSafety::imageCheckAvailable()) {
                $mime = match (strtolower($image['extension'])) {
                    'png' => 'image/png',
                    'webp' => 'image/webp',
                    default => 'image/jpeg',
                };
                $safety = app(ContentSafety::class);
                $verdict = $safety->image($image['bytes'], $mime);
                if ($verdict === ContentSafety::UNCHECKED) {
                    return null;
                }
                if ($verdict !== null) {
                    $this->lastBlocked = $verdict;
                    $safety->record($userId, 'picture', $verdict, mb_substr($prompt, 0, 300));

                    return null;
                }
            }
            $cost = match ($provider) {
                'nano_libo' => (float) config('chatflex.images.nano_libo.cost_usd', 0),
                'nano_libo_fal' => Fal::cost(Fal::fit($size)),
                'cloudflare' => (float) config('chatflex.images.cloudflare.cost_usd', 0),
                'gemini' => (float) config('chatflex.images.gemini_cost_usd', 0),
                default => 0.0,
            };
            try {
                DB::table('image_draws')->insert(['user_id' => $userId, 'provider' => $provider, 'cost_usd' => $cost, 'created_at' => now()]);
            } catch (Throwable) {
                // Counting must never cost the customer their picture.
            }

            $name = self::keep($image['bytes'], $image['extension']);
            $this->drawn[] = ['name' => $name, 'provider' => $provider];

            return $name;
        }

        return null;
    }

    /**
     * «حسّن الدقة»: the same picture, twice as big. Nano Libo's GPU runs a super-resolution model
     * (real new detail, nothing redrawn); when the GPU can't, the server enlarges it smoothly and
     * sharpens it. Either way the picture itself never changes, so faces stay the same.
     */
    public function sharper(string $source, ?int $userId = null): ?string
    {
        if (! Storage::disk('local')->exists('generated/'.$source)) {
            return null;
        }
        $bytes = (string) Storage::disk('local')->get('generated/'.$source);
        $provider = 'nano_libo';
        $image = null;
        if (self::nanoLiboReady()) {
            $url = (string) preg_replace('#/draw/?$#', '', rtrim((string) config('chatflex.images.nano_libo.url'), '/')).'/upscale';
            // A sleeping GPU gets a little over a minute to wake; then the server enlarges it itself.
            $until = microtime(true) + 70;
            @set_time_limit(200);
            while (true) {
                $status = 0;
                try {
                    $response = Http::withToken(trim((string) config('chatflex.images.nano_libo.key', '')))->asJson()
                        ->connectTimeout(5)->timeout(60)->post($url, ['image' => base64_encode($bytes), 'scale' => 2]);
                    $status = $response->status();
                    $image = $response->successful() ? self::checked($response->body()) : null;
                } catch (Throwable) {
                    $image = null;
                }
                // Done, an older GPU server without /upscale (404), or the GPU did not wake in time.
                if ($image !== null || $status === 404 || microtime(true) >= $until) {
                    break;
                }
                Sleep::for(8)->seconds();
            }
        }
        if ($image === null) {
            $provider = 'local';
            $image = self::enlarge($bytes);
        }
        if ($image === null) {
            return null;
        }
        try {
            DB::table('image_draws')->insert(['user_id' => $userId, 'provider' => $provider, 'cost_usd' => $provider === 'nano_libo' ? (float) config('chatflex.images.nano_libo.cost_usd', 0) : 0.0, 'created_at' => now()]);
        } catch (Throwable) {
            // Counting must never cost the customer their picture.
        }

        return self::keep($image['bytes'], $image['extension']);
    }

    /**
     * Twice as big (long side at most 2048) with a gentle sharpen, using GD.
     *
     * @return array{bytes: string, extension: string}|null
     */
    public static function enlarge(string $bytes): ?array
    {
        if (! function_exists('imagecreatefromstring')) {
            return null;
        }
        $picture = @imagecreatefromstring($bytes);
        if ($picture === false) {
            return null;
        }
        $width = imagesx($picture);
        $height = imagesy($picture);
        $scale = min(2.0, 2048 / max($width, $height, 1));
        if ($scale <= 1.0) {
            return null;
        }
        $big = @imagescale($picture, (int) round($width * $scale), (int) round($height * $scale), IMG_BICUBIC);
        if ($big === false) {
            // Some GD builds have no bicubic scaling: resample instead.
            $big = imagecreatetruecolor((int) round($width * $scale), (int) round($height * $scale));
            if ($big === false || ! imagecopyresampled($big, $picture, 0, 0, 0, 0, imagesx($big), imagesy($big), $width, $height)) {
                return null;
            }
        }
        imageconvolution($big, [[0, -1, 0], [-1, 12, -1], [0, -1, 0]], 8, 0);
        ob_start();
        imagejpeg($big, null, 92);

        return self::checked((string) ob_get_clean());
    }

    /** A picture that people, faces, hands or writing make hard to draw well. */
    public static function hard(string $prompt): bool
    {
        return preg_match(self::HARD, $prompt) === 1;
    }

    /**
     * Small open models draw flat, soft pictures from a short description: ask for the finish a
     * professional picture has (sharp detail, good light), as a photo unless a style was asked for.
     */
    public static function polish(string $prompt): string
    {
        if (str_contains($prompt, 'sharp focus') || str_starts_with($prompt, 'Edit this picture') || str_starts_with($prompt, 'Redraw this')) {
            return $prompt;
        }
        $finish = preg_match(self::STYLED, $prompt) === 1
            ? 'clean composition, rich colours, crisp detail, sharp focus, high quality'
            : 'professional photograph, natural lighting, realistic textures, crisp detail, sharp focus, high dynamic range, high quality';

        return rtrim($prompt, ' .,').', '.$finish;
    }

    /** Nano Banana stops for the month once its spend reaches the owner's ceiling (0 = no ceiling). */
    public static function geminiBudgetLeft(): bool
    {
        $budget = (float) config('chatflex.images.gemini_monthly_budget_usd', 0);
        if ($budget <= 0) {
            return true;
        }
        try {
            $spent = (float) DB::table('image_draws')->where('provider', 'gemini')->where('created_at', '>=', now()->startOfMonth())->sum('cost_usd');
        } catch (Throwable) {
            return true;
        }

        return $spent < $budget;
    }

    /** Our own drawn picture in a reply (the first one), as its file name under generated/. */
    public static function pictureIn(string $content, ?string $name = null): ?string
    {
        preg_match_all('/\/api\/v1\/pictures\/([a-z0-9]{40}\.(?:jpg|png|webp))\)/', $content, $matches);
        foreach ($matches[1] as $found) {
            if (($name === null || $found === $name) && Storage::disk('local')->exists('generated/'.$found)) {
                return $found;
            }
        }

        return null;
    }

    /**
     * The job for a button under a drawn picture: «حسّن الدقة» (hd), «فرّغ الخلفية» (bg) or
     * «4 اختيارات ثانية» (more). Null when the picture is not ours or not in this reply.
     *
     * @return array<string, mixed>|null
     */
    public static function actionJob(string $action, string $content, string $picture): ?array
    {
        if (! in_array($action, self::ACTIONS, true) || self::pictureIn($content, $picture) === null) {
            return null;
        }
        $prompt = preg_match(self::DREW, $content, $match) === 1 ? trim($match[2]) : '';
        $seed = random_int(1, 999999);
        $size = @getimagesizefromstring((string) Storage::disk('local')->get('generated/'.$picture));
        [$width, $height] = is_array($size) && $size[0] > 0 && $size[1] > 0 ? [(int) $size[0], (int) $size[1]] : [1024, 1024];
        // Double the long side up to 2048, keeping the shape; sizes divisible by 16 for the model.
        $scale = min(2.0, 2048 / max($width, $height));
        $big = [max(512, (int) (round($width * $scale / 16) * 16)), max(512, (int) (round($height * $scale / 16) * 16))];

        return match ($action) {
            'hd' => ['n' => 1, 'act' => 'hd', 'src' => $picture, 'seed' => $seed, 'w' => $big[0], 'h' => $big[1], 'o' => $prompt,
                'p' => 'Redraw this exact picture at a higher resolution: identical composition, subject, faces, colours and style; '
                    .'sharper and cleaner fine detail, crisp edges, no noise, no blur, nothing added or removed.'.($prompt === '' ? '' : ' The picture shows: '.$prompt)],
            'bg' => ['n' => 1, 'act' => 'bg', 'src' => $picture, 'seed' => $seed, 'w' => $width, 'h' => $height, 'o' => $prompt,
                'p' => 'Redraw this exact picture with the background removed: keep the main subject exactly as it is (shape, colours, details) '
                    .'and place it alone on a pure white studio background with a soft natural shadow under it. No other objects, no text.'],
            default => $prompt === '' ? null : ['n' => 4, 'act' => 'more', 'seed' => $seed, 'w' => 1024, 'h' => 1024, 'p' => $prompt],
        };
    }

    /** The last photo the customer sent in this chat (for «same man, new clothes»), kept for drawing. */
    public static function lastPhoto(int $conversationId): ?string
    {
        $path = Message::where('conversation_id', $conversationId)->where('role', 'user')->whereNotNull('image_path')
            ->latest('id')->value('image_path');
        if (! is_string($path) || ! Storage::disk('local')->exists($path)) {
            return null;
        }

        return self::keep((string) Storage::disk('local')->get($path), pathinfo($path, PATHINFO_EXTENSION) ?: 'jpg');
    }

    public static function keep(string $bytes, string $extension): string
    {
        $name = Str::lower(Str::random(40)).'.'.$extension;
        Storage::disk('local')->put('generated/'.$name, $bytes);

        return $name;
    }

    /**
     * @param  array{0: int, 1: int}  $size
     * @return array{bytes: string, extension: string}|null
     */
    private function pollinations(string $prompt, int $seed, array $size, ?string $source): ?array
    {
        $key = trim((string) config('chatflex.images.pollinations_key', ''));
        $query = ['width' => $size[0], 'height' => $size[1], 'seed' => $seed, 'safe' => 'true', 'nologo' => 'true'];
        if ($source !== null) {
            if ($key === '') {
                return null;
            }
            $query += ['model' => 'kontext', 'image' => url('/api/v1/pictures/'.$source)];
        }
        try {
            $request = Http::connectTimeout(5)->timeout(90);
            if ($key !== '') {
                $request = $request->withToken($key);
            }
            $response = $request->get('https://image.pollinations.ai/prompt/'.rawurlencode($prompt), $query);
        } catch (Throwable) {
            return null;
        }

        return $response->successful() ? self::checked($response->body()) : null;
    }

    /**
     * «نانو ليبو» on our GPU (tools/nano_libo/serve_modal.py): JSON in, picture bytes out.
     *
     * @param  array{0: int, 1: int}  $size
     * @return array{bytes: string, extension: string}|null
     */
    /**
     * A photo job needs Nano Libo (the free fallback would draw a stranger). When the GPU is asleep
     * it wakes in about two minutes, so keep asking while the customer plays snake (the app waits 150 s).
     *
     * @param  array{0: int, 1: int}  $size
     * @return array{bytes: string, extension: string}|null
     */
    private function nanoLiboWaking(string $prompt, int $seed, array $size, ?string $source): ?array
    {
        $image = $this->nanoLibo($prompt, $seed, $size, $source);
        if ($image !== null || $source === null || ! self::nanoLiboReady()) {
            return $image;
        }
        @set_time_limit(200);
        $until = microtime(true) + (float) config('chatflex.images.nano_libo.wake_seconds', 125);
        while ($image === null && microtime(true) < $until) {
            Sleep::for(8)->seconds();
            $image = $this->nanoLibo($prompt, $seed, $size, $source);
        }

        return $image;
    }

    private function nanoLibo(string $prompt, int $seed, array $size, ?string $source): ?array
    {
        if (! self::nanoLiboReady()) {
            return null;
        }
        // The 24 GB GPU draws up to 1536 on the long side; bigger asks keep their shape at that size.
        $fit = min(1.0, 1536 / max($size[0], $size[1], 1));
        $body = ['prompt' => $prompt, 'seed' => $seed, 'width' => (int) (round($size[0] * $fit / 16) * 16), 'height' => (int) (round($size[1] * $fit / 16) * 16)];
        // The GPU loads the approved version once and keeps it (tools/nano_libo/server.py).
        $version = Versions::current();
        if ($version !== null) {
            $body['lora'] = ['name' => 'nano-libo-v'.$version->number, 'url' => Versions::url($version), 'scale' => (float) config('chatflex.nano_libo.lora_scale')];
        }
        if ($source !== null) {
            if (! Storage::disk('local')->exists('generated/'.$source)) {
                return null;
            }
            $body['image'] = base64_encode((string) Storage::disk('local')->get('generated/'.$source));
        }
        try {
            $response = Http::withToken(trim((string) config('chatflex.images.nano_libo.key', '')))->asJson()
                ->connectTimeout(5)->timeout(80)->post(rtrim((string) config('chatflex.images.nano_libo.url'), '/'), $body);
        } catch (Throwable) {
            return null;
        }

        return $response->successful() ? self::checked($response->body()) : null;
    }

    /**
     * Cloudflare Workers AI, FLUX.2 klein 4B: a multipart form in, the picture as base64 JSON out.
     *
     * It draws at most `daily_limit` pictures a UTC day, and a 429 from Cloudflare (the free
     * allowance is used up) stops it until the next UTC day. With a customer's photo, a refusal
     * gives null: the photo is never dropped to draw a stranger from the words alone.
     *
     * @param  array{0: int, 1: int}  $size
     * @return array{bytes: string, extension: string}|null
     */
    private function cloudflare(string $prompt, int $seed, array $size, ?string $source): ?array
    {
        if (! self::cloudflareReady() || Cache::has(self::cloudflareKey('stopped')) || Cache::has('cloudflare-draw:busy')) {
            return null;
        }
        $reference = null;
        if ($source !== null) {
            $reference = Storage::disk('local')->exists('generated/'.$source)
                ? self::cloudflareReference((string) Storage::disk('local')->get('generated/'.$source)) : null;
            if ($reference === null) {
                return null;
            }
        }
        // One place in today's allowance is taken before asking, and given back when no picture comes.
        $counter = self::cloudflareKey('count');
        Cache::add($counter, 0, now()->addDays(2));
        if (Cache::increment($counter) > (int) config('chatflex.images.cloudflare.daily_limit', 90)) {
            Cache::decrement($counter);

            return null;
        }
        // The model draws 256 to 1920 on each side; bigger asks keep their shape.
        $fit = min(1.0, 1920 / max($size[0], $size[1], 1));
        $side = fn (int $pixels): int => max(256, min(1920, (int) (round($pixels * $fit / 16) * 16)));
        $url = 'https://api.cloudflare.com/client/v4/accounts/'.rawurlencode(trim((string) config('chatflex.images.cloudflare.account_id')))
            .'/ai/run/'.ltrim((string) config('chatflex.images.cloudflare.model'), '/');
        $image = null;
        try {
            $request = Http::withToken(trim((string) config('chatflex.images.cloudflare.token')))->acceptJson()
                ->asMultipart()->connectTimeout(5)->timeout(80);
            if ($reference !== null) {
                $request = $request->attach('input_image_0', $reference, 'reference.jpg', ['Content-Type' => 'image/jpeg']);
            }
            $response = $request->post($url, [
                ['name' => 'prompt', 'contents' => $prompt],
                ['name' => 'width', 'contents' => (string) $side($size[0])],
                ['name' => 'height', 'contents' => (string) $side($size[1])],
                ['name' => 'seed', 'contents' => (string) $seed],
            ]);
            $status = $response->status();
            $code = (int) $response->json('errors.0.code', 0);
            if ($response->successful()) {
                // The REST answer wraps the picture in «result»; the binding's shape has it at the top.
                $encoded = $response->json('result.image') ?? $response->json('image');
                $image = is_string($encoded) ? self::checked((string) base64_decode($encoded, true)) : null;
            } elseif ($status === 429 && $code === 3040) {
                // Cloudflare is out of capacity for the moment, not out of our allowance.
                Cache::put('cloudflare-draw:busy', true, now()->addMinutes(5));
            } elseif ($status === 429) {
                Cache::put(self::cloudflareKey('stopped'), true, now('UTC')->endOfDay());
            }
            if ($image === null) {
                // Only the status and Cloudflare's error number: never the token, the prompt or the photo.
                Log::warning('Cloudflare picture failed', ['status' => $status, 'code' => $code]);
            }
        } catch (Throwable $exception) {
            Log::warning('Cloudflare picture failed', ['error' => class_basename($exception)]);
        }
        if ($image === null) {
            Cache::decrement($counter);
        }

        return $image;
    }

    /** Cloudflare only takes reference photos smaller than 512x512: the customer's photo, made to fit. */
    private static function cloudflareReference(string $bytes): ?string
    {
        if (! function_exists('imagecreatefromstring')) {
            return null;
        }
        $picture = @imagecreatefromstring($bytes);
        if ($picture === false) {
            return null;
        }
        $width = imagesx($picture);
        $height = imagesy($picture);
        $scale = min(1.0, 504 / max($width, $height, 1));
        if ($scale < 1.0) {
            $small = imagecreatetruecolor(max(1, (int) floor($width * $scale)), max(1, (int) floor($height * $scale)));
            if ($small === false || ! imagecopyresampled($small, $picture, 0, 0, 0, 0, imagesx($small), imagesy($small), $width, $height)) {
                return null;
            }
            $picture = $small;
        }
        ob_start();
        imagejpeg($picture, null, 90);
        $reference = (string) ob_get_clean();

        return $reference === '' ? null : $reference;
    }

    /**
     * fal draws with the approved version, only while there is one and today's ceiling allows it.
     * It cannot see a photo, so photo jobs never come here.
     *
     * @param  array{0: int, 1: int}  $size
     * @return array{bytes: string, extension: string}|null
     */
    private function nanoLiboFal(string $prompt, int $seed, array $size): ?array
    {
        $size = Fal::fit($size);
        try {
            $version = Fal::ready() ? Versions::current() : null;
            if ($version === null || Fal::paused() || ! Fal::budgetLeft($size)) {
                return null;
            }
            $bytes = app(Fal::class)->draw($prompt, $seed, $size, Versions::url($version));
        } catch (Throwable) {
            return null;
        }

        return $bytes === null ? null : self::checked($bytes);
    }

    /** @return array{bytes: string, extension: string}|null */
    /** @param  array{0: int, 1: int}  $size */
    private function gemini(string $prompt, ?string $source, array $size = [1024, 1024]): ?array
    {
        $key = trim((string) config('chatflex.speech.gemini.key', ''));
        if ($key === '') {
            return null;
        }
        $parts = [['text' => $prompt]];
        if ($source !== null && Storage::disk('local')->exists('generated/'.$source)) {
            $bytes = (string) Storage::disk('local')->get('generated/'.$source);
            $parts[] = ['inlineData' => ['mimeType' => (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes), 'data' => base64_encode($bytes)]];
        }
        // Ask for the picture's shape and, for «حسّن الدقة», 2K; a model that does not know these settings
        // answers 400, and then the plain request is sent.
        $ratio = $size[0] === $size[1] ? '1:1' : ($size[0] < $size[1] ? '9:16' : '16:9');
        $image = ['aspectRatio' => $ratio] + (max($size) > 1024 ? ['imageSize' => '2K'] : []);
        $response = null;
        foreach ([['responseModalities' => ['IMAGE'], 'imageConfig' => $image], ['responseModalities' => ['IMAGE']]] as $generation) {
            try {
                $response = Http::withHeaders(['x-goog-api-key' => $key])->acceptJson()->asJson()->connectTimeout(5)->timeout(90)
                    ->post(config('chatflex.live.base_url').'/v1beta/models/'.config('chatflex.images.gemini_model').':generateContent', [
                        'contents' => [['role' => 'user', 'parts' => $parts]],
                        'generationConfig' => $generation,
                    ]);
            } catch (Throwable) {
                return null;
            }
            if ($response->status() !== 400) {
                break;
            }
        }
        if ($response === null || ! $response->successful()) {
            return null;
        }
        foreach ((array) $response->json('candidates.0.content.parts', []) as $part) {
            $data = $part['inlineData']['data'] ?? null;
            if (is_string($data)) {
                return self::checked((string) base64_decode($data, true));
            }
        }

        return null;
    }

    /** @return array{bytes: string, extension: string}|null */
    private static function checked(string $bytes): ?array
    {
        $types = ['image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp'];
        $mime = $bytes === '' ? null : (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes);

        return isset($types[$mime]) && strlen($bytes) < 12 * 1024 * 1024 ? ['bytes' => $bytes, 'extension' => $types[$mime]] : null;
    }
}
