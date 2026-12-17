<?php

namespace App\Domains\Ai\Search;

use App\Models\Message;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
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

    private const MARKERS = ['[[DRAW4]]', '[[DRAW]]', '[[EDIT]]', '[[AD]]', '[[RESTYLE]]'];

    public const FAILED = "\n\n(ما قدرتش نرسمها توا 🙏 جرّب بعد شوية.)";

    private const SIZES = ['square' => [768, 768], 'story' => [432, 768]];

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
            ."[[RESTYLE]] الستايل بالإنجليزي: لما يبعت صورته ويطلب يحولها (كرتون، لوحة، صورة رسمية للسيرة الذاتية، أنمي)\n"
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

    public function extract(string $reply, int $conversationId, callable $photo, string $asked = ''): string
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
            $job ??= $words === '' ? null : $this->job($marker, $words, $conversationId, $photo, $asked);
        }
        $text = trim(implode("\n", $kept));
        if ($job === null) {
            return $text;
        }

        return ($text === '' ? '🎨' : $text).self::pending($job);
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
        return self::nanoLiboReady() || config('chatflex.images.gemini') || trim((string) config('chatflex.images.pollinations_key', '')) !== '';
    }

    /** «نانو ليبو», our own picture model, is set up. */
    public static function nanoLiboReady(): bool
    {
        return trim((string) config('chatflex.images.nano_libo.url', '')) !== '';
    }

    /** Redrawing someone's photo needs a model that reads pictures. */
    public static function canRestyle(): bool
    {
        return self::canDrawMany();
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
        if (isset($job['src']) && ! self::canRestyle()) {
            return "\n\n(تحويل الصور يحتاج تفعيل خدمة الرسم المدفوعة أو مفتاح Pollinations، قول لصاحب ChatFlex 🙏)";
        }
        $count = ($job['n'] ?? 1) === 4 && self::canDrawMany() ? 4 : 1;
        $size = $count === 4 ? [512, 512] : [(int) ($job['w'] ?? 768), (int) ($job['h'] ?? 768)];
        $source = isset($job['src']) && is_string($job['src']) ? $job['src'] : null;
        $names = [];
        $started = microtime(true);
        for ($i = 0; $i < $count && microtime(true) - $started < 75; $i++) {
            $name = $this->draw($prompt, $seed + $i, $size, $source, $userId, $paid);
            if ($name !== null) {
                $names[] = $name;
            }
        }
        if ($names === []) {
            return $source !== null ? "\n\n(ما قدرتش نرسمها من صورتك توا 🙏 الرسّام كان نايم وقاعد يصحى، قول «عاود» بعد دقيقة.)" : self::FAILED;
        }
        $title = isset($job['ad']) ? 'AD::'.str_replace(['::', ']', "\n"], ' ', $job['ad']['h']).'::'.str_replace(['::', ']', "\n"], ' ', $job['ad']['s']) : 'صورة من ChatFlex';
        $pictures = implode('', array_map(fn ($name) => "\n\n![".$title.']('.$url.$name.')', $names));
        $note = ($job['n'] ?? 1) === 4 && $count === 1 ? "\n\n(رسمتلك وحدة؛ الأربع اختيارات تحتاج تفعيل الرسم الكامل.)" : '';

        return $pictures.$note."\n[[DREW:".$seed.':'.str_replace([']', "\n"], ' ', $prompt).']]';
    }

    /**
     * Makes one picture and keeps it; returns its file name under generated/.
     *
     * «نانو ليبو» draws first. Nano Banana (Gemini, billed per picture) only draws paid pictures:
     * first for redrawing a customer's photo (the hard job), otherwise only when Libo fails.
     * Pollinations (free) is the last resort.
     *
     * @param  array{0: int, 1: int}  $size
     */
    public function draw(string $prompt, int $seed, array $size = [768, 768], ?string $source = null, ?int $userId = null, bool $paid = false): ?string
    {
        $order = $source !== null && $paid ? ['gemini', 'nano_libo', 'pollinations'] : ['nano_libo', 'gemini', 'pollinations'];
        // Free Pollinations ignores the photo (its photo model needs a key) and would draw a stranger.
        if ($source !== null && trim((string) config('chatflex.images.pollinations_key', '')) === '') {
            $order = array_values(array_diff($order, ['pollinations']));
        }
        foreach ($order as $provider) {
            $image = match ($provider) {
                'nano_libo' => $this->nanoLiboWaking($prompt, $seed, $size, $source),
                'gemini' => config('chatflex.images.gemini') && $paid ? $this->gemini($prompt, $source) : null,
                default => $this->pollinations($prompt, $seed, $size, $source),
            };
            if ($image === null) {
                continue;
            }
            $cost = match ($provider) {
                'nano_libo' => (float) config('chatflex.images.nano_libo.cost_usd', 0),
                'gemini' => (float) config('chatflex.images.gemini_cost_usd', 0),
                default => 0.0,
            };
            try {
                DB::table('image_draws')->insert(['user_id' => $userId, 'provider' => $provider, 'cost_usd' => $cost, 'created_at' => now()]);
            } catch (Throwable) {
                // Counting must never cost the customer their picture.
            }

            return self::keep($image['bytes'], $image['extension']);
        }

        return null;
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
        $body = ['prompt' => $prompt, 'seed' => $seed, 'width' => $size[0], 'height' => $size[1]];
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

    /** @return array{bytes: string, extension: string}|null */
    private function gemini(string $prompt, ?string $source): ?array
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
        try {
            $response = Http::withHeaders(['x-goog-api-key' => $key])->acceptJson()->asJson()->connectTimeout(5)->timeout(90)
                ->post(config('chatflex.live.base_url').'/v1beta/models/'.config('chatflex.images.gemini_model').':generateContent', [
                    'contents' => [['role' => 'user', 'parts' => $parts]],
                    'generationConfig' => ['responseModalities' => ['IMAGE']],
                ]);
        } catch (Throwable) {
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
