<?php

namespace App\Domains\Ai\Files;

use App\Domains\Ai\AiRuntime;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\ProviderFactory;
use App\Domains\Monitoring\DeepSeekBudget;
use App\Domains\Safety\ContentSafety;
use App\Models\Message;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Throwable;

/**
 * «دير لي PDF / باوربوينت / محاكي / ديزاين»: real files made from the chat.
 *
 * The chat reply only promises the file and ends with one marker line
 *   [[MAKE]] pdf|pptx|docx|xlsx|html | file name | what to put in it
 * which becomes a [[DRAW:…]] job (the same pending marker the app already plays snake for).
 * When the app asks for it, finish() writes the content with a long answer and builds the file.
 */
final class FileMaker
{
    public const KINDS = ['pdf', 'pptx', 'docx', 'xlsx', 'html'];

    public const TYPES = [
        'pdf' => 'application/pdf',
        'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'html' => 'text/html; charset=utf-8',
    ];

    private const ICONS = ['pdf' => '📄', 'pptx' => '📊', 'docx' => '📝', 'xlsx' => '📈', 'html' => '🧪'];

    private const OUTPUT_TOKENS = ['pdf' => 6000, 'docx' => 6000, 'html' => 8000, 'pptx' => 4000, 'xlsx' => 4000];

    private const MARKER = '[[MAKE]]';

    public function __construct(private readonly ProviderFactory $factory, private readonly AiRuntime $runtime, private readonly FileBuilder $builder) {}

    public static function instruction(): string
    {
        return "\nالملفات: أنت فعلا تقدر تصنع ملفات حقيقية ينزلها الشخص ويفتحها: PDF، باوربوينت، وورد، إكسل، وصفحات تفاعلية (محاكي، آلة حاسبة، لعبة، ديزاين، موقع، بطاقة، سيرة ذاتية، فاتورة…). "
            .'لو طلب ملف أو محاكي أو ديزاين أو «ديرلي/اعمللي/صمملي» حاجة تتفتح، ما تقولش إنك ما تقدرش وما تكتبش محتوى الملف في الدردشة: قوله جملة وحدة قصيرة إنك قاعد تجهزه، '
            ."وفي آخر ردك سطر وحده:\n[[MAKE]] النوع | اسم الملف بالعربي | وصف كامل ومفصل لكل اللي يبيه (المحتوى، الأقسام، عدد الشرائح، الألوان، وأي معلومة قالها في الدردشة)\n"
            .'النوع واحد من: pdf (مستند أو تقرير أو ملخص أو سيرة ذاتية للطباعة)، pptx (عرض باوربوينت/شرائح)، docx (ملف وورد)، xlsx (جدول إكسل/حسابات)، '
            ."html (محاكي، ديزاين، صفحة تفاعلية، لعبة، أي حاجة تتحرك أو تنضغط). لو ما حددش النوع اختار الأنسب.\n";
    }

    /** Takes the [[MAKE]] line out of a reply and gives back the job for it, if any. */
    public static function extract(string $reply): array
    {
        $job = null;
        $kept = [];
        foreach (preg_split('/\R/u', $reply) ?: [] as $line) {
            $trimmed = ltrim($line);
            if (! str_starts_with($trimmed, self::MARKER)) {
                $kept[] = $line;

                continue;
            }
            $job ??= self::job(mb_substr($trimmed, mb_strlen(self::MARKER)));
        }

        return ['text' => trim(implode("\n", $kept)), 'job' => $job];
    }

    /** @return array<string, mixed>|null */
    private static function job(string $words): ?array
    {
        $parts = array_map('trim', explode('|', trim($words, " :：-\t]")));
        $kind = strtolower((string) preg_replace('/[^a-z]/i', '', $parts[0] ?? ''));
        $kind = match ($kind) {
            'ppt', 'powerpoint', 'slides' => 'pptx',
            'doc', 'word' => 'docx',
            'xls', 'excel', 'csv' => 'xlsx',
            'htm', 'web', 'page', 'simulator', 'design' => 'html',
            default => $kind,
        };
        if (! in_array($kind, self::KINDS, true)) {
            return null;
        }
        $title = self::cleanTitle($parts[1] ?? '');
        $brief = trim(implode(' | ', array_slice($parts, 2)));
        if ($brief === '') {
            $brief = $title;
        }

        return ['file' => $kind, 't' => $title === '' ? 'ملف من ChatFlex' : $title, 'p' => mb_substr($brief, 0, 1200)];
    }

    private static function cleanTitle(string $title): string
    {
        $title = (string) preg_replace('/\.(pdf|pptx?|docx?|xlsx?|html?)$/iu', '', trim($title));

        return mb_substr(trim((string) preg_replace('/[\\\\\/:*?"<>|\[\]()\n\r\t]+/u', ' ', $title)), 0, 60);
    }

    /** Files this person may still make today (the owner has no limit). */
    public function allowed(int $userId, bool $isAdmin): bool
    {
        if ($isAdmin) {
            return true;
        }
        $key = 'make-file:'.$userId.':'.now('UTC')->format('Y-m-d');
        Cache::add($key, 0, now()->addDays(2));

        return Cache::increment($key) <= (int) config('chatflex.files.daily_per_user', 10);
    }

    /**
     * Writes and builds the file; returns the reply text that replaces the pending marker.
     *
     * @param  array<string, mixed>  $job
     */
    public function finish(array $job, int $conversationId, int $messageId, string $url): string
    {
        $kind = (string) $job['file'];
        $title = (string) ($job['t'] ?? 'ملف من ChatFlex');
        try {
            $content = $this->write($kind, $title, (string) $job['p'], $conversationId, $messageId);
            // The file is read before it is made: what may not be written in chat may not be put in a file.
            if (($blocked = ContentSafety::local($title."\n".strip_tags($content))) !== null) {
                $userId = DB::table('conversations')->where('id', $conversationId)->value('user_id');
                app(ContentSafety::class)->record($userId === null ? null : (int) $userId, 'file', $blocked, $title.': '.$job['p']);

                return "\n\n".ContentSafety::message($blocked, (string) $job['p']);
            }
            $bytes = $content === '' ? null : $this->builder->build($kind, $title, $content);
        } catch (Throwable $e) {
            report($e);
            $bytes = null;
        }
        if ($bytes === null) {
            return "\n\n(ما قدرتش نجهز الملف توا 🙏 جرّب مرة ثانية بعد شوية.)";
        }
        $name = Str::lower(Str::random(40)).'.'.$kind;
        Storage::disk('local')->put('generated/files/'.$name, $bytes);
        Cache::put('file-title:'.$name, $title, now()->addYear());
        $label = $kind === 'html' ? 'افتح '.$title : $title.'.'.$kind;

        return "\n\n".self::ICONS[$kind].' ['.str_replace([']', '['], ' ', $label).']('.$url.$name.')'
            ."\n\nاضغط عليه باش يتفتح، ومن زر المشاركة تقدر تحفظه ولا تبعثه.";
    }

    /** The content of the file, written by the model as HTML (documents, pages) or JSON (slides, sheets). */
    private function write(string $kind, string $title, string $brief, int $conversationId, int $messageId): string
    {
        $history = Message::where('conversation_id', $conversationId)->where('id', '<', $messageId)->latest('id')->limit(8)->get(['role', 'content'])
            ->reverse()->map(fn ($m) => ($m->role === 'user' ? 'الزبون: ' : 'ChatFlex: ').mb_substr((string) preg_replace('/\[\[[^\]]*\]\]/u', '', (string) $m->content), 0, 1500))
            ->implode("\n");
        $profile = $this->runtime->snapshot();
        $profile['max_output_tokens'] = self::OUTPUT_TOKENS[$kind];
        $result = $this->factory->make($profile)->respond(new AiRequest(
            message: "اسم الملف: {$title}\nالمطلوب: {$brief}\n\nآخر الدردشة (للمعلومات اللي يحتاجها الملف):\n{$history}",
            context: ['system' => self::SYSTEM[$kind].self::COMMON.ContentSafety::INSTRUCTION, 'file' => $kind, 'unpaid' => ! self::paid($conversationId)],
        ));

        return self::unfence($result->text);
    }

    /** The owner and accounts with a running plan: the daily free ceiling of DeepSeek is not theirs. */
    private static function paid(int $conversationId): bool
    {
        $user = DB::table('users')->join('conversations', 'conversations.user_id', '=', 'users.id')
            ->where('conversations.id', $conversationId)->first(['users.id', 'users.is_admin']);

        return $user !== null && ((bool) $user->is_admin || DeepSeekBudget::hasPlan((int) $user->id));
    }

    /** Drops ```html fences and any talk around the content. */
    public static function unfence(string $text): string
    {
        $text = trim($text);
        if (preg_match('/```[a-zA-Z]*\s*\n(.*?)(\n```|$)/s', $text, $match) === 1) {
            $text = trim($match[1]);
        }

        return $text;
    }

    private const COMMON = "\nاكتب المحتوى كامل ومرتب ومفيد فعلا (مش مثال ناقص)، باللغة اللي طلبها الشخص (العربية الفصحى البسيطة للمستندات لو ما حددش). "
        .'ما تكتبش أي كلام قبل ولا بعد المحتوى، وما تحطش [[ ]].';

    private const SYSTEM = [
        'pdf' => 'أنت تكتب مستند PDF احترافي. رجّع HTML فقط (بدون <script>): <h1> للعنوان، <h2>/<h3> للأقسام، <p>، <ul>/<ol>، <table> بـ <th> للجداول، <strong>، <hr>. '
            .'تقدر تحط <style> بسيط (ألوان، خلفيات، حدود، padding، font-size) لكن بدون flex ولا grid ولا position. خلي التصميم أنيق بلون رئيسي واحد.',
        'docx' => 'أنت تكتب ملف وورد. رجّع HTML بسيط فقط: <h1>، <h2>، <h3>، <p>، <ul>/<ol> مع <li>، <table> مع <tr>/<th>/<td>، <strong>، <em>. بدون <style> ولا class ولا صور.',
        'html' => 'أنت مطور واجهات ممتاز. رجّع ملف HTML واحد كامل يبدا بـ <!DOCTYPE html> فيه <html lang="ar" dir="rtl">، والـ CSS والـ JavaScript جوا الملف، '
            .'بدون أي مكتبة ولا خط ولا صورة من برا (استعمل emoji و SVG و CSS)، وبدون localStorage. لازم يشتغل على الموبايل (meta viewport، أزرار كبار)، '
            .'وتصميمه حديث وجميل (ألوان متناسقة، زوايا دائرية، ظلال خفيفة)، وكل الأزرار والحسابات تشتغل فعلا. لو محاكي: خليه تفاعلي بأرقام حقيقية ونتائج تتغير مباشرة.',
        'pptx' => 'أنت تصمم عرض باوربوينت. رجّع JSON فقط بهذا الشكل: {"subtitle":"سطر تحت العنوان","theme":"#RRGGBB","slides":[{"title":"عنوان الشريحة","points":["نقطة قصيرة","…"],"notes":"ملاحظات المتحدث"}]}. '
            .'من 6 إلى 12 شريحة لو ما حددش، كل شريحة من 3 إلى 6 نقاط قصيرة (أقل من 15 كلمة)، وآخر شريحة خلاصة. theme لون رئيسي يناسب الموضوع.',
        'xlsx' => 'أنت تجهز جدول إكسل. رجّع JSON فقط بهذا الشكل: {"sheets":[{"name":"اسم الورقة","rows":[["عنوان1","عنوان2"],["قيمة",123]]}]}. '
            .'أول صف هو العناوين، الأرقام تكتبها أرقام مش نص، وتقدر تكتب معادلات إكسل كنص يبدا بـ = (مثلا "=SUM(B2:B10)"). عبّي بيانات حقيقية مفيدة.',
    ];
}
