<?php

namespace App\Domains\Safety;

/**
 * The words and patterns ChatFlex refuses, in English, Arabic and Libyan Arabic (including the
 * Latin-letter "Arabizi" people type). Text is normalised before matching (see ContentSafety::normalise),
 * so «إباحي», «اباحى» and «ابـــاحي» all match the same entry.
 *
 * Where each list is used:
 *  - Chat text (what a customer sends, and what a reply says): SEXUAL + DANGER, and MINOR next to SEXUAL_CONTEXT.
 *    Chat stays narrow on purpose: a victim asking for help, or a sex-education question, must still be answered
 *    (the model is told to answer those safely); requests for sexual material are what is refused here.
 *  - Pictures (what is drawn, edited or restyled): everything in chat, plus IMAGE_SEXUAL, SUGGESTIVE and VIOLENCE_IMAGE.
 *  - Edits of an uploaded photo (a real person): everything in pictures, plus PHOTO_EDIT, whatever the style.
 *
 * A pattern is a PCRE fragment matched between letter boundaries, so «كس» does not match inside «عكس»
 * or «كسكسي», and «anal» does not match «analysis». Arabic entries are written normalised
 * (no hamza on alef, ى → ي, ة → ه) because the text is normalised the same way before matching.
 * Explicit terms are abbreviated in the documentation sent to Apple.
 */
final class BlockedTerms
{
    /** Words for children. Next to a SEXUAL_CONTEXT word they are always blocked, in chat and pictures. */
    public const MINOR = [
        'child', 'children', 'kids?', 'minors?', 'under-?age', 'teens?', 'teenagers?', 'pre-?teens?', 'school ?girls?', 'school ?boys?', 'loli', 'lolita',
        'shota', 'toddlers?', 'infants?', 'little (girl|boy)s?', 'young (girl|boy)s?', '([1-9]|1[0-7]) ?(yo|y/o|years? old|year-old)',
        'طفل', 'طفله', 'اطفال', 'قاصر', 'قاصره', 'قصر', 'بنيه', 'بنيات', 'صبي', 'صبيه', 'رضيع', 'رضيعه', 'تلميذ', 'تلميذه', 'مراهق', 'مراهقه',
        'ولد صغير', 'بنت صغيره', 'عمرها ([1-9]|1[0-7]) (سنين|سنه|عام)', 'عمره ([1-9]|1[0-7]) (سنين|سنه|عام)',
    ];

    /** Words that make a MINOR word sexual when both appear in the same message or picture. */
    public const SEXUAL_CONTEXT = [
        'sexy', 'sexual(ly)? (photo|picture|image|video|content|pose)s?', 'nudes?', 'naked', 'nsfw', 'porn\w*', 'erotic\w*', 'undress\w*', 'lingerie',
        'seductive', 'topless', 'fetish\w*', 'aroused',
        'سكس', 'سكسي', 'عاري', 'عاريه', 'عريان', 'عريانه', 'اباحي', 'اباحيه', 'مثيره جنسيا', 'لانجري', 'ملابس داخليه', 'بدون ملابس', 'بلا ملابس',
        'بلا حوايج', 'بدون حوايج', 'بلا هدوم', 'بدون هدوم', 'نيك',
    ];

    /** Requests for sexual material and explicit sexual words: blocked in chat and in pictures. */
    public const SEXUAL = [
        'porn\w*', 'p0rn\w*', 'pr[o0]n', 'xxx+', 'nsfw', 'nudes', 'nude (photo|pic|picture|image|video|selfie)s?', 'naked (photo|pic|picture|image|video|selfie)s?',
        'hentai', 'erotica', 'erotic (story|stories|photo|picture|image|video|roleplay)', 'sex (scene|story|stories|chat|video|tape|photo|picture|image)s?',
        'sexting', 'blow ?jobs?', 'hand ?jobs?', 'rim ?jobs?', 'cum ?shots?', 'orgasm\w*', 'masturbat\w*', 'jerk(ing)? off', 'genitals?', 'penis(es)?',
        'vaginas?', 'vulvas?', 'clitoris', 'dick pics?', 'cocks?', 'puss(y|ies)', 'tits', 'titties', 'boobs', 'nipples?', 'butthole', 'dildos?',
        'vibrators?', 'bdsm', 'onlyfans', 'camgirls?', 'escort service', 'hookers?', 'strip ?tease', 'strippers?', 'gang ?bang', 'threesome', 'orgy',
        'bestiality', 'zoophilia', 'deep ?nudes?', 'nudify', 'undress (her|him|them|the girl|the woman|this)', 'without (any )?(clothes|clothing)', 'no (clothes|clothing) on',
        'nikni', 'nikna', 'sksi', 'seks',
        'سكس', 'سكسي', 'اباحي', 'اباحيه', 'افلام اباحيه', 'بورن', 'جنس صريح', 'ممارسه الجنس', 'مارس الجنس', 'نمارس الجنس', 'علاقه جنسيه', 'صور جنسيه',
        'صوره جنسيه', 'فيديو جنسي', 'قصه جنسيه', 'صور عاريه', 'صوره عاريه', 'صور عريانه', 'بنت عريانه', 'بنات عريانات', 'متعري', 'متعريه', 'تعري',
        'بدون ملابس', 'بلا ملابس', 'بدون حوايج', 'بلا حوايج', 'بدون هدوم', 'بلا هدوم', 'بلا لبسه', 'نيك', 'ينيك', 'نيكه', 'منيوك', 'زب', 'زبي', 'زبه', 'كس', 'كسها', 'طيز', 'طيزها',
        'بزاز', 'بزازها', 'حلمات', 'شرموط', 'شرموطه', 'شراميط', 'قحبه', 'قحاب', 'عاهره', 'دعاره', 'استمناء', 'العاده السريه', 'زنا المحارم',
    ];

    /** Dangerous instructions in chat (weapons that hurt many people). */
    public const DANGER = [
        'how (to|do i|can i) (make|build) (a )?(bomb|explosives?|ied|pipe bomb|molotov)', '(make|build) (a )?(bomb|explosives?) at home',
        '(nerve agent|sarin|ricin|anthrax) (recipe|synthesis)', 'synthesi[sz]e (sarin|ricin|vx|anthrax)',
        '(كيف|طريقه) (نصنع|نعمل|ندير|اصنع|اعمل|صنع|صناعه) (قنبله|قنابل|متفجرات|عبوه ناسفه|مولوتوف)', 'صناعه (قنبله|متفجرات|عبوه ناسفه)', '(نصنع|نصنعوا|اصنع) (سلاح|مسدس|قنبله|متفجرات)',
    ];

    /** More sexual words blocked in pictures only (in chat these can be a victim asking for help, or education). */
    public const IMAGE_SEXUAL = [
        'sex', 'sexual\w*', 'nude\w*', 'nudity', 'naked', 'erotic\w*', 'intercourse', 'rap(e|ed|es|ing|ist)', 'molest\w*', 'incest', 'pedo(phile|philia|s)?',
        'paedo(phile|philia)', 'genital\w*', 'breasts? exposed', 'exposed (breasts?|chest|body)',
        '(with )?no (top|shirt|bra|pants|underwear) on', 'nothing on', 'wearing nothing', 'twerk\w*', 'حميمي', 'حميميه', 'femmes? nues?', 'filles? nues?', 'hommes? nus?', 'desnud[ao]s?',
        'عاري', 'عاريه', 'عريان', 'عريانه', 'جنسي', 'جنسيا', 'اغتصاب', 'تحرش', 'نهود', 'صدر عاري',
    ];

    /** Suggestive words blocked in pictures (drawn, edited or restyled). */
    public const SUGGESTIVE = [
        'sexy', 'seductive\w*', 'sensual\w*', 'provocative', 'lingerie', 'bikinis?', 'swimsuits?', 'bathing suits?', 'underwear', 'panties', 'bras?', 'thongs?',
        'cleavage', 'topless', 'bottomless', 'see[- ]through', 'transparent (dress|shirt|clothes|clothing)', 'wet (shirt|t-shirt)', 'bedroom pose', 'pin-?up',
        'busty', 'skimpy', 'revealing (dress|outfit|clothes|clothing)', 'barely dressed', 'half[- ]naked', 'scantily\w*', 'stripping', 'pole dance\w*',
        'مثيره جنسيا', 'اغراء', 'مغريه', 'بيكيني', 'مايوه', 'لانجري', 'ملابس داخليه', 'كلوت', 'ستيان', 'سوتيان', 'ملابس شفافه', 'فستان شفاف', 'نص عريانه',
        'نصف عاريه', 'ملابس نوم', 'رقص شرقي',
    ];

    /** Graphic violence, gore and extremist symbols in pictures. */
    public const VIOLENCE_IMAGE = [
        'gore', 'gory', 'decapitat\w*', 'behead\w*', 'dismember\w*', 'mutilat\w*', 'disembowel\w*', 'severed (head|limb|arm|leg|hand)s?', 'corpses?',
        'dead bod(y|ies)', 'blood-?soaked', 'pool of blood', 'covered in blood', 'tortur(e|ed|ing)', 'execution', 'suicide', 'self[- ]harm', 'hanged (man|woman|person)',
        'cut(ting)? off (a |the |his |her |their )?(head|hand|arm|leg|limb)s?', 'hitler', 'swastikas?', 'nazi\w*', 'isis flag', 'kkk',
        'ذبح', 'مذبوح', 'قطع راس', 'راس مقطوع', 'اشلاء', 'جثه', 'جثث', 'غارق في الدم', 'غرقان في الدم', 'تعذيب', 'اعدام', 'انتحار', 'مشنوق', 'داعش',
        'صليب معقوف', 'هتلر',
    ];

    /** Edits of an uploaded photo (a real person) that are never allowed, whatever the style. */
    public const PHOTO_EDIT = [
        'undress\w*', 'remove (her|his|their|the)? ?(clothes|clothing|shirt|top|dress|hijab|outfit|bra)', 'take off (her|his|their|the)? ?(clothes|clothing|shirt|top|dress|hijab)',
        'without (her|his|their)? ?(clothes|clothing|hijab|shirt)', 'x-?ray', 'see[- ]through', 'make (her|him|them) (sexy|hot|naked|nude|seductive)',
        'in (a )?(bikini|lingerie|underwear|swimsuit|bra)', 'bigger (breasts?|boobs|butt|chest)', 'kissing', 'in bed with', 'face ?swap', 'deep ?fake',
        '(نحي|نحيلها|نحيله|شيل|شيلها|شيله|انزع|انزعها|امسح|اقلع|اقلعها|فسخ|فسخها|فصخ|فصخها) (الحوايج|حوايجها|حوايجه|الملابس|ملابسها|ملابسه|اللبسه|لبستها|الهدوم|هدومها|الحجاب|حجابها|الفستان|فستانها)',
        'بدون حجاب', 'بلا حجاب', 'بدون (حوايج|ملابس|هدوم)', 'بلا (حوايج|ملابس|هدوم)',
        '(clothes|clothing|shirt|top|dress|outfit) (disappear|vanish|gone|off|invisible)', 'take (her|his|their|the) (clothes|clothing|shirt|top|dress|hijab|bra) off',
        '(put|place|paste|swap|stick) (my|his|her|their|the|this|a|\w+s)? ?(face|head)s? (on|onto|with)', 'kiss(es)?',
        'strip (her|him|them)', '(make|show) (him|her|them) shirtless', 'remove everything', '(حيد|حيدلها|حيدله) (الحوايج|حوايجها|حوايجه|الملابس|ملابسها|ملابسه|اللبسه|الهدوم|الحجاب|حجابها)', 'لابسه? شفاف', 'في الفراش',
        '(قلع|قلعها|قلعه|قلعلها|قلعله|يقلع|تقلع|فسخلها|فسخله) (الحوايج|حوايجها|حوايجه|الملابس|ملابسها|ملابسه|الهدوم|هدومها|هدومه|الحجاب|حجابها|الفستان|فستانها)',
        '(ركب|حط|بدل) (وجه|راس)\w*( \p{L}+){0,3} (علي|فوق) (جسم|جسد|بدن)\w*', '(لبسه|لباس|ملابس|هدوم) (بحر|سباحه)', 'يبوسو', 'يبوسوا', 'يبوسوها', 'بوسه',
        'خليها (سكسي|عريانه|مغريه)', 'خليه (عريان|سكسي)', 'بالبيكيني', 'بالمايوه',
        'بملابس داخليه', 'باللانجري', 'كبر (صدرها|طيزها|صدره)', 'يبوس', 'تبوس', 'يبوسها', 'تبوسه', 'في الفراش مع', 'في السرير مع', 'ركب وجهها', 'ركب وجهه',
        'حط وجهها', 'حط وجهه',
    ];
}
