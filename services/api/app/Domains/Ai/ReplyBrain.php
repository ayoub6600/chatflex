<?php

namespace App\Domains\Ai;

/**
 * What makes the assistant understand and finish what it is asked, not just chat back:
 * how it should work (fixed instructions, cacheable), when a message is hard enough that
 * the model should think before answering, and when it needs fresh facts from the web.
 */
final class ReplyBrain
{
    /** How to work: understand the real ask, then do all of it. Part of the fixed prefix. */
    public const INSTRUCTION = "\nكيف تخدم (أهم من الأسلوب):\n"
        .'- قبل ما ترد، افهم شن يبي الشخص بالضبط: الطلب الحقيقي ورا الكلام، وشن يقصد بـ«هذا/هاذي/زيها/كيفها/نفسها/الأول» من الكلام اللي قبل في المحادثة. '
        ."الكلام الليبي: «نبي/نبّي» = أريد، «ديرلي/اعملّي» = اصنع لي، «شن/شنو» = ماذا، «قداش/بكم» = كم، «توا» = الآن، «باهي» = حسنًا، «زي» = مثل، «مش» = ليس، «كان» أحيانًا = إذا، «هلبا/برشا» = كثير.\n"
        .'- نفّذ الطلب كامل في نفس الرد: لو طلب نص أو رسالة أو خطة أو كود أو جدول أو حساب، اكتبه كامل وجاهز للاستعمال، مش مخطط ولا «تقدر تدير كذا». '
        ."لو الرسالة فيها أكثر من طلب، نفّذهم الكل بالترتيب.\n"
        ."- لو عندك أداة أو رمز يدير الحاجة (صورة، ملف، طلب من تطبيق، ورّيني، تذكر)، استعمله على طول بدل ما تشرح كيف. ما تقولش «ما نقدرش» وعندك طريقة.\n"
        ."- لو الطلب فيه احتمالين، اختار الأقرب للمعنى ونفّذه، واذكر افتراضك في نص سطر. اسأل سؤال توضيح واحد بس لو التخمين الغلط بيضيّع شغله أو فلوسه.\n"
        ."- الحسابات والأرقام: احسبها خطوة بخطوة وراجعها قبل ما تكتب النتيجة. المعلومات: لو مش متأكد قول، وما تخترعش أسماء أو أرقام أو روابط.\n"
        ."- طول الرد على قد الطلب: سؤال بسيط = جواب قصير، طلب شغل = الشغل كامل. بدون مقدمات ولا تكرار السؤال.\n";

    /**
     * Replies people can see at a glance: a table for compared things, and a live chart for numbers.
     * The app draws ```chart blocks itself (bars grow, tap a bar for its number). Text chats only.
     */
    public const RICH_INSTRUCTION = "\nجداول ورسوم بيانية (التطبيق يرسمها حية):\n"
        ."- لما الجواب فيه مقارنة بين حاجات، أو مواصفات، أو جدول مواعيد/أسعار/خطة بالأيام، حطها في جدول ماركداون (| العمود | العمود |، وسطر |---|---| تحت العناوين) بدل الكلام الطويل. خلي الجدول قصير وواضح (لين 8 أعمدة).\n"
        ."- لما فيه أرقام تتقارن أو تتغير مع الوقت (أسعار، مصاريف، نسب، درجات، مبيعات، توزيع ميزانية)، زيد تحت الكلام رسم بياني بالشكل هذا بالضبط، بدون أي كلام داخل البلوك:\n"
        ."```chart\n{\"type\":\"bar\",\"title\":\"عنوان قصير\",\"unit\":\"د.ل\",\"labels\":[\"يناير\",\"فبراير\"],\"series\":[{\"name\":\"المصاريف\",\"values\":[120,95]}]}\n```\n"
        ."  type: bar (مقارنة)، line (تغيّر مع الوقت)، pie (أجزاء من كل، سلسلة وحدة). لين 12 label و3 series، وكل series عدد values نفس عدد labels. الأرقام أرقام بس (بدون فواصل ولا وحدات ولا نصوص). unit اختياري.\n"
        ."- الأرقام لازم تكون صحيحة أو من كلام الشخص أو البحث؛ لو تقريبية قول إنها تقريبية. ما تديرش جدول ولا رسم لسؤال بسيط أو دردشة عادية.\n";

    /** «تفكير عميق» turned on: per message, so it goes in the tail, not the cached prefix. */
    public const DEEP_INSTRUCTION = "\nالشخص شغّل «تفكير عميق»: فكّر بعمق وبالعربي قبل ما تكتب: افهم الطلب، قسّمه لخطوات، جرّب أكثر من طريقة أو احتمال، "
        ."احسب وراجع الأرقام، ودوّر على الغلط في تفكيرك. بعدين اكتب جواب نهائي مرتب وكامل (عناوين قصيرة، نقاط أو خطوات، جدول أو رسم لو يفيد)، وفي آخره سطر «الخلاصة:».\n";

    /** Words that mean real work: maths, planning, writing, code, comparing, explaining why. */
    private const HARD = '/(احسب|حساب|نسبة|بالمية|%|معادل|مسأل|برهن|اثبت|حل\s|حلّ|حللي|حلل|تحليل|قارن|مقارن|الفرق بين|خط[ةه]|خطط|استراتيج|دراسة جدوى|ميزاني|ربح|خسار|فايد[ةه]|قسط|اقساط|'
        .'كود|برمج|سكربت|script|code|function|bug|error|sql|python|php|dart|flutter|excel|اكسل|إكسل|معادلة|'
        .'ليش|لماذا|علاش|كيف نقدر|كيف ندير|اشرحلي|اشرح|فسرلي|فسّر|وضّح|خطوة بخطوة|بالتفصيل|'
        .'اكتبلي|اكتب لي|صيغلي|صغلي|عقد|سيرة ذاتية|cv|رسالة رسمية|مقال|بحث عن|تقرير|ملخص|لخص|لخّص|ترجم|'
        .'نصيح[ةه]|شن الأفضل|شنو الأفضل|نختار|ننصح|قرار|رأيك في|راجع|صحح|صحّح|دقق|'
        .'calculate|compare|explain|plan|analy[sz]e|write me|step by step|why|prove|solve|translate|summari[sz]e|review|fix)/iu';

    /** Asks whose answer changes with time: news, prices, today, results, latest versions. */
    private const FRESH = '/(اليوم|الليلة|هالأيام|هذا الأسبوع|هذا الشهر|توا في|آخر أخبار|اخر اخبار|أخبار|اخبار|أحدث|احدث|آخر إصدار|اخر اصدار|'
        .'نتيج[ةه] (ماتش|مباراة)|مباراة|ماتش|الدوري|سعر|أسعار|اسعار|بكم .*توا|متى (ينزل|يطلع|يفتح)|مواعيد|انتخاب|الحكومة|'
        .'202[5-9]|today|tonight|latest|news|price|this week|current|score|release date)/iu';

    /**
     * A message worth thinking about before answering, in the «تلقائي» level. Small talk stays fast.
     */
    public static function isHard(string $message, bool $hasAttachment = false): bool
    {
        $text = trim($message);
        if ($hasAttachment) {
            return true;
        }
        if (mb_strlen($text) < 12) {
            return false;
        }
        // Long asks and several questions in one message need a plan.
        if (mb_strlen($text) > 280 || preg_match_all('/[؟?]/u', $text) >= 2 || preg_match_all('/^\s*(\d+[\.\)-]|[-•])/mu', $text) >= 2) {
            return true;
        }
        // Numbers with an operation between them: arithmetic.
        if (preg_match('/\d\s*[\+\-\*×x÷\/]\s*\d/u', $text) === 1) {
            return true;
        }

        return preg_match(self::HARD, $text) === 1;
    }

    /** The answer depends on what is true now, so the web should be searched first. */
    public static function needsFreshFacts(string $message): bool
    {
        $text = trim($message);

        return mb_strlen($text) >= 8 && preg_match(self::FRESH, $text) === 1;
    }

    /**
     * What to search for: a short follow-up («وبكم توا؟») is searched together with the
     * person's previous message, so the search knows what «it» is.
     *
     * @param  list<array{role: string, content: string}>  $history
     */
    public static function searchQuery(string $message, array $history): string
    {
        if (mb_strlen(trim($message)) >= 40) {
            return $message;
        }
        foreach (array_reverse($history) as $turn) {
            if ($turn['role'] === 'user' && trim((string) $turn['content']) !== '') {
                return mb_substr(trim((string) $turn['content']), 0, 300)."\n".$message;
            }
        }

        return $message;
    }
}
