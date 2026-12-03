<?php

namespace App\Domains\Teaching;

/**
 * Reads the likely mood of a message from Libyan/Arabic words and emoji, so the assistant
 * can answer with matching warmth. It is a hint for the model, never shown to the person.
 */
final class EmotionReader
{
    public const ABUSIVE_REASON = 'الزبون استعمل كلام مسيء. كيف تبيني نرد على هالنوع من الكلام؟';

    public const MOODS = ['abusive', 'sad', 'angry', 'worried', 'happy', 'neutral'];

    /** @var array<string, list<string>> Normalized words (see DialectTeacher::normalize). */
    private const WORDS = [
        'abusive' => ['حمار', 'حماره', 'كلب', 'كلبه', 'حيوان', 'غبي', 'غبيه', 'يلعن', 'لعنه', 'زبالة', 'زباله', 'وسخ', 'وسخه',
            'خرا', 'زق', 'منيك', 'شرموط', 'شرموطه', 'قحبه', 'عاهره', 'طز'],
        'sad' => ['حزين', 'حزينه', 'زعلان', 'زعلانه', 'مقهور', 'مقهوره', 'ضايق', 'ضايقه', 'متضايق', 'متضايقه', 'مهموم', 'مهمومه',
            'مكسور', 'مكسوره', 'مخنوق', 'مخنوقه', 'وحيد', 'وحيده', 'بكيت', 'نبكي', 'تعبان', 'تعبانه', 'مدبرس', 'مدبرسه', 'اكتئاب',
            'توفي', 'توفت', 'مات', 'ماتت', 'يرحمه', 'يرحمها', 'فقدت', 'خسرت', 'فشلت', 'طاح', 'ندمان', 'مقطوع'],
        'angry' => ['معصب', 'معصبه', 'متنرفز', 'متنرفزه', 'منرفز', 'زهقت', 'قرفت', 'نصابين', 'نصب', 'سرقه', 'خايب', 'تافه', 'حرام'],
        'worried' => ['خايف', 'خايفه', 'قلقان', 'قلقانه', 'متوتر', 'متوتره', 'مرعوب', 'مرعوبه', 'مشغول', 'خوف', 'قلق', 'توتر'],
        'happy' => ['فرحان', 'فرحانه', 'مبسوط', 'مبسوطه', 'مستانس', 'مستانسه', 'نجحت', 'تخرجت', 'تزوجت', 'خطبت', 'مبروك',
            'فرحه', 'الحمدلله', 'حمدلله', 'نحبك', 'تسلم', 'روعه', 'ممتاز', 'يعطيك'],
    ];

    /** @var array<string, list<string>> */
    private const EMOJI = [
        'abusive' => ['🖕'],
        'sad' => ['😢', '😭', '💔', '☹', '🙁', '😞', '😔', '😿', '🥺'],
        'angry' => ['😡', '🤬', '😠', '😤'],
        'worried' => ['😟', '😰', '😨', '😥', '😬'],
        'happy' => ['😂', '🤣', '😍', '❤', '🥳', '🎉', '😁', '😊', '😄', '🥰', '👏'],
    ];

    public function __construct(private readonly DialectTeacher $teacher) {}

    public function read(string $message): string
    {
        $words = array_flip(explode(' ', $this->teacher->normalize($message)));
        $scores = [];
        foreach (self::WORDS as $mood => $list) {
            $scores[$mood] = count(array_filter($list, fn ($word) => isset($words[$word])));
            foreach (self::EMOJI[$mood] as $emoji) {
                $scores[$mood] += substr_count($message, $emoji);
            }
        }
        if (preg_match('/ه{3,}|خخخ/u', $message) === 1) {
            $scores['happy']++;
        }
        arsort($scores);
        $mood = array_key_first($scores);

        // Ties keep the declared order, so sadness outranks a polite "الحمدلله".
        if ($scores['abusive'] > 0) {
            return 'abusive';
        }
        foreach (['sad', 'angry', 'worried', 'happy'] as $candidate) {
            if ($scores[$candidate] > 0 && $scores[$candidate] === $scores[$mood]) {
                return $candidate;
            }
        }

        return 'neutral';
    }

    public function guidance(string $mood): ?string
    {
        return match ($mood) {
            'abusive' => 'الشخص استعمل كلام مسيء أو بذيء. ما تردش بإساءة ولا تعيد كلامه، وما تعظش وعظ طويل. رد بهدوء واحترام، وحط حد بلطف (مثلاً: خلينا نحكوا باحترام ونقدر نعاونك)، وبعدين ارجع للموضوع لو فيه سؤال.',
            'sad' => 'الشخص يبان حزين أو متضايق. ابدا بتعاطف صادق وقصير (مثلاً: سلامتك، ربي يصبرك)، اسمعه وما تستعجلش بالحلول، وما تهوّنش من إحساسه. خلي ردك هادي ودافي. لو فيه أي كلام عن إيذاء النفس، شجعه بلطف يكلم حد يثق فيه أو جهة مختصة.',
            'angry' => 'الشخص يبان معصب. خليك هادي، اعترف بزعله بدون جدال، واعتذر لو الغلط من الخدمة، وبعدين ركّز على الحل بخطوات واضحة.',
            'worried' => 'الشخص يبان قلقان أو خايف. طمّنه بهدوء، وعطيه معلومة واضحة وخطوة بسيطة يقدر يديرها توا.',
            'happy' => 'الشخص يبان فرحان. شاركه فرحته بحماس طبيعي (مثلاً: مبروك، ربي يتمم بخير)، وخلي الرد خفيف ومبسوط.',
            default => null,
        };
    }
}
