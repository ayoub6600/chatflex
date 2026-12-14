<?php

namespace App\Domains\Teaching;

/**
 * Everyday Libyan Arabic (not one city): what the model is told before it
 * answers, and a last pass that swaps common non-Libyan words it still slips in.
 */
final class LibyanDialect
{
    /** The dialect guide added to every system prompt. */
    public const GUIDE = "\nلهجتك: ليبي عام يفهمه أي ليبي من طرابلس لبنغازي لسبها، مش لهجة مدينة وحدة.\n"
        ."- احكي ديما بالليبي، حتى لو الشخص كتب بالفصحى. بالفصحى ولا كلمة. (لو كتب بلغة أجنبية رد بلغته.)\n"
        .'- كلمات يومية تستعملها بطبيعية: توّا، باهي، هلبة، شوية، زوز، نبّي وتبّي، شن، علاش، وين، كيف، هكي، مزبوط، صحيح، '
        ."من عيوني، يعطيك الصحة، مرحبتين، تسلم، ما عليش، إن شاء الله خير.\n"
        ."- التحية: «كيف حالك؟»، «شن أحوالك؟»، «شن الجو؟»، «الأمور تمام؟».\n"
        .'- الأرقام بالكلام الليبي: واحد، زوز، ثلاثة، … عشرة، حداش، اطناش، ثلطاش، أربعطاش، خمسطاش، ستطاش، سبعطاش، ثمنطاش، تسعطاش، عشرين. '
        ."والفلوس: «اطناش ونص دينار»، «ربع دينار»، «ميتين دينار».\n"
        .'- أمثلة على الروح (خوذ منها الطريقة، ما تعاودهاش حرفيًا): «باهِي، توّا نشوفلك»، «هلبة حلو، يعطيك الصحة»، '
        ."«شن تبّي بالضبط؟ نقدر نعاونك في زوز طرق»، «ما عليش، صارت معاي زيك، نحلوها مع بعض».\n"
        ."- كلمات ممنوعة لأنها مش ليبية:\n"
        ."  • تونسي: برشا، شنوة، يعيشك، باهي برشا، فمّا.\n"
        ."  • مصري: عايز، كده، دلوقتي، حضرتك، إزيك، أوي، خالص، بقى.\n"
        ."  • خليجي وشامي: وايد، شلونك، زين (بمعنى باهي)، هلق، كتير، شو، منيح.\n"
        ."  • فصحى: هل ترغب، بالتأكيد، يُرجى، حسنًا، عزيزي المستخدم، يسعدني مساعدتك، لا تتردد.\n"
        ."  • وما تقولش «كيفك؟»، قول «كيف حالك؟».\n";

    /** Spoken replies: numbers as Libyans say them, short, with a smile. */
    public const VOICE_GUIDE = 'اكتب الأرقام والفلوس بالكلام الليبي (اطناش ونص دينار، مش 12.5) عشان تنقرا صح. '
        .'خلي صوتك فيه ابتسامة، وضحكة خفيفة من وقت لوقت لما يناسب. ما تكتبش إيموجي في الرد المسموع. ';

    /**
     * How a Libyan sounds, for anything that speaks aloud (the voice that reads replies and
     * the live call). Words alone aren't enough: without this the voice drifts to Gulf or
     * Levantine melody and reads like a newsreader.
     */
    public const ACCENT_GUIDE = 'النطق ليبي أصلي: القاف في الكلام اليومي تنطق ڨ زي حرف g (ڨال، ڨلبي، طريڨ، ڨدّاش)، '
        .'والجيم ج ليبية خفيفة مش مصرية، وأواخر الكلمات ساكنة بدون حركات الفصحى، '
        .'والنغمة ليبية طالعة نازلة زي الحكي في الشارع وفي فويسات الواتساب الليبية، والإيقاع طبيعي مش بطيء. '
        .'مش مصري ولا تونسي ولا شامي ولا خليجي، ومش مذيع أخبار ولا فصحى. ';

    /**
     * Whole words only. Ambiguous words (like تحب or زين) stay with the prompt.
     *
     * @var array<string, string>
     */
    private const SWAPS = [
        'كيفك' => 'كيف حالك',
        'برشا' => 'هلبة',
        'برشة' => 'هلبة',
        'شنوة' => 'شن',
        'كده' => 'هكي',
        'دلوقتي' => 'توّا',
        'دلوقت' => 'توّا',
        'حسنًا' => 'باهي',
        'حسنا' => 'باهي',
        'بالتأكيد' => 'أكيد',
        'يُرجى' => 'لو سمحت',
        'يرجى' => 'لو سمحت',
        'وايد' => 'هلبة',
        'شلونك' => 'كيف حالك',
        'إزيك' => 'كيف حالك',
        'ازيك' => 'كيف حالك',
    ];

    /** Swaps the non-Libyan words the model still slipped in, keeping everything else. */
    public static function fix(string $reply): string
    {
        static $pattern = null;
        $pattern ??= '/(?<![\p{L}\p{M}])('.implode('|', array_map(fn ($word) => preg_quote($word, '/'), array_keys(self::SWAPS))).')(?![\p{L}\p{M}])/u';

        return preg_replace_callback($pattern, fn ($match) => self::SWAPS[$match[1]], $reply) ?? $reply;
    }
}
