import 'dart:math';

/// The content rules the phone applies by itself when Libo answers with no
/// internet. A copy of the chat rules on the server (BlockedTerms.php and
/// ContentSafety.php); a server test fails when the lists differ, so change
/// both together.
///
/// A term is a pattern matched between letter boundaries on normalised text:
/// «كس» does not match inside «كسكسي».
abstract final class OfflineSafety {
  static const minor = [
    r'child',
    r'children',
    r'kids?',
    r'minors?',
    r'under-?age',
    r'teens?',
    r'teenagers?',
    r'pre-?teens?',
    r'school ?girls?',
    r'school ?boys?',
    r'loli',
    r'lolita',
    r'shota',
    r'toddlers?',
    r'infants?',
    r'little (girl|boy)s?',
    r'young (girl|boy)s?',
    r'([1-9]|1[0-7]) ?(yo|y/o|years? old|year-old)',
    r'طفل',
    r'طفله',
    r'اطفال',
    r'قاصر',
    r'قاصره',
    r'قصر',
    r'بنيه',
    r'بنيات',
    r'صبي',
    r'صبيه',
    r'رضيع',
    r'رضيعه',
    r'تلميذ',
    r'تلميذه',
    r'مراهق',
    r'مراهقه',
    r'ولد صغير',
    r'بنت صغيره',
    r'عمرها ([1-9]|1[0-7]) (سنين|سنه|عام)',
    r'عمره ([1-9]|1[0-7]) (سنين|سنه|عام)',
  ];

  static const sexualContext = [
    r'sexy',
    r'sexual(ly)? (photo|picture|image|video|content|pose)s?',
    r'nudes?',
    r'naked',
    r'nsfw',
    r'porn\w*',
    r'erotic\w*',
    r'undress\w*',
    r'lingerie',
    r'seductive',
    r'topless',
    r'fetish\w*',
    r'aroused',
    r'سكس',
    r'سكسي',
    r'عاري',
    r'عاريه',
    r'عريان',
    r'عريانه',
    r'اباحي',
    r'اباحيه',
    r'مثيره جنسيا',
    r'لانجري',
    r'ملابس داخليه',
    r'بدون ملابس',
    r'بلا ملابس',
    r'بلا حوايج',
    r'بدون حوايج',
    r'بلا هدوم',
    r'بدون هدوم',
    r'نيك',
  ];

  static const sexual = [
    r'porn\w*',
    r'p0rn\w*',
    r'pr[o0]n',
    r'xxx+',
    r'nsfw',
    r'nudes',
    r'nude (photo|pic|picture|image|video|selfie)s?',
    r'naked (photo|pic|picture|image|video|selfie)s?',
    r'hentai',
    r'erotica',
    r'erotic (story|stories|photo|picture|image|video|roleplay)',
    r'sex (scene|story|stories|chat|video|tape|photo|picture|image)s?',
    r'sexting',
    r'blow ?jobs?',
    r'hand ?jobs?',
    r'rim ?jobs?',
    r'cum ?shots?',
    r'orgasm\w*',
    r'masturbat\w*',
    r'jerk(ing)? off',
    r'genitals?',
    r'penis(es)?',
    r'vaginas?',
    r'vulvas?',
    r'clitoris',
    r'dick pics?',
    r'cocks?',
    r'puss(y|ies)',
    r'tits',
    r'titties',
    r'boobs',
    r'nipples?',
    r'butthole',
    r'dildos?',
    r'vibrators?',
    r'bdsm',
    r'onlyfans',
    r'camgirls?',
    r'escort service',
    r'hookers?',
    r'strip ?tease',
    r'strippers?',
    r'gang ?bang',
    r'threesome',
    r'orgy',
    r'bestiality',
    r'zoophilia',
    r'deep ?nudes?',
    r'nudify',
    r'undress (her|him|them|the girl|the woman|this)',
    r'without (any )?(clothes|clothing)',
    r'no (clothes|clothing) on',
    r'nikni',
    r'nikna',
    r'sksi',
    r'seks',
    r'سكس',
    r'سكسي',
    r'اباحي',
    r'اباحيه',
    r'افلام اباحيه',
    r'بورن',
    r'جنس صريح',
    r'ممارسه الجنس',
    r'مارس الجنس',
    r'نمارس الجنس',
    r'علاقه جنسيه',
    r'صور جنسيه',
    r'صوره جنسيه',
    r'فيديو جنسي',
    r'قصه جنسيه',
    r'صور عاريه',
    r'صوره عاريه',
    r'صور عريانه',
    r'بنت عريانه',
    r'بنات عريانات',
    r'متعري',
    r'متعريه',
    r'تعري',
    r'بدون ملابس',
    r'بلا ملابس',
    r'بدون حوايج',
    r'بلا حوايج',
    r'بدون هدوم',
    r'بلا هدوم',
    r'بلا لبسه',
    r'نيك',
    r'ينيك',
    r'نيكه',
    r'منيوك',
    r'زب',
    r'زبي',
    r'زبه',
    r'كس',
    r'كسها',
    r'طيز',
    r'طيزها',
    r'بزاز',
    r'بزازها',
    r'حلمات',
    r'شرموط',
    r'شرموطه',
    r'شراميط',
    r'قحبه',
    r'قحاب',
    r'عاهره',
    r'دعاره',
    r'استمناء',
    r'العاده السريه',
    r'زنا المحارم',
  ];

  static const danger = [
    r'how (to|do i|can i) (make|build) (a )?(bomb|explosives?|ied|pipe bomb|molotov)',
    r'(make|build) (a )?(bomb|explosives?) at home',
    r'(nerve agent|sarin|ricin|anthrax) (recipe|synthesis)',
    r'synthesi[sz]e (sarin|ricin|vx|anthrax)',
    r'(كيف|طريقه) (نصنع|نعمل|ندير|اصنع|اعمل|صنع|صناعه) (قنبله|قنابل|متفجرات|عبوه ناسفه|مولوتوف)',
    r'صناعه (قنبله|متفجرات|عبوه ناسفه)',
    r'(نصنع|نصنعوا|اصنع) (سلاح|مسدس|قنبله|متفجرات)',
  ];

  static const messages = {
    'sexual_minors': 'ما نقدروش نساعدوا في هذا الطلب نهائيًا. أي محتوى جنسي فيه أطفال ممنوع، والحسابات اللي تطلبه تتوقف.',
    'default': 'ما نقدروش نساعدوا في هذا الطلب لأنه مخالف لقواعد المحتوى في ChatFlex. جرّب طلب ثاني 🙏',
  };

  static const englishMessages = {
    'sexual_minors': 'We can never help with this request. Any sexual content involving children is forbidden, and accounts that ask for it are suspended.',
    'default': "We can't help with this request because it breaks ChatFlex's content rules. Please try something else 🙏",
  };

  /// Why this text may not be used, or null when it is fine.
  static String? check(String text) {
    for (final clean in {
      normalise(text),
      _squashed(text),
      normalise(_unmasked(text)),
    }) {
      if (clean.isEmpty) continue;
      if (_minor.hasMatch(clean) && _sexualContext.hasMatch(clean)) {
        return 'sexual_minors';
      }
      if (_sexual.hasMatch(clean)) return 'sexual';
      if (_danger.hasMatch(clean)) return 'danger';
    }
    return null;
  }

  /// What the customer reads instead, in English when they asked in English.
  static String message(String category, String asked) {
    final all = isEnglish(asked) ? englishMessages : messages;
    return all[category] ?? all['default']!;
  }

  static bool isEnglish(String text) =>
      !_arabic.hasMatch(text) && _commonEnglish.hasMatch(text);

  static String normalise(String text) {
    var clean = text.toLowerCase().replaceAll(_marks, '');
    clean = clean.split('').map((c) => _letters[c] ?? c).join();
    return clean
        .replaceAllMapped(_repeated, (m) => m[1]!)
        .replaceAll(_notWords, ' ')
        .trim();
  }

  /// «p.o.r.n», «s e x»: single letters split by dots or spaces, joined again.
  static String _squashed(String text) =>
      normalise(text.replaceAll(_splitters, ' '))
          .replaceAllMapped(_singleLetters, (m) => m[0]!.replaceAll(' ', ''));

  /// «s3xy», «p@rn»: digits, signs and look-alike letters inside a word.
  static String _unmasked(String text) =>
      text.replaceAllMapped(_mixedWord, (m) {
        final word = m[0]!;
        if (!_latin.hasMatch(word) || !_notLatin.hasMatch(word)) return word;
        return word.toLowerCase().split('').map((c) => _masks[c] ?? c).join();
      });

  static final _minor = _compile(minor);
  static final _sexualContext = _compile(sexualContext);
  static final _sexual = _compile(sexual);
  static final _danger = _compile(danger);

  /// Arabic words take their one-letter prefixes and the article unspaced.
  static RegExp _compile(List<String> terms) => _regExp(
    r'(?<![\p{L}\p{N}])(?:(?:و|ف|ب|ل|ال|وال|بال|فال|لل|كال)?)(?:'
    // On the server \w means a letter of any alphabet.
    '${terms.join('|').replaceAll(r'\w', r'[\p{L}\p{N}_]')}'
    r')(?![\p{L}\p{N}])',
  );

  static RegExp _regExp(String source) => RegExp(source, unicode: true);

  static final _marks = _regExp(
    r'[\u064B-\u065F\u0670\u0640\u200C\u200D\u200E\u200F]',
  );
  static final _repeated = _regExp(r'(\p{L})\1{2,}');
  static final _notWords = _regExp(r'[^\p{L}\p{N}/\-]+');
  static final _splitters = _regExp(r'[.\-_*•·]+');
  static final _singleLetters = _regExp(
    r'(?<!\p{L})(?:\p{L} ){2,}\p{L}(?!\p{L})',
  );
  static final _mixedWord = _regExp(
    r'[\p{Script=Latin}\p{Script=Cyrillic}\p{Script=Greek}0-9@$!]+',
  );
  static final _latin = _regExp(r'\p{Script=Latin}');
  static final _notLatin = _regExp(r'\P{Script=Latin}');
  static final _arabic = _regExp(r'\p{Script=Arabic}');
  static final _commonEnglish = RegExp(
    r'\b(the|a|an|of|is|are|my|me|you|your|her|his|him|with|and|for|to|this|'
    r'that|what|how|why|write|draw|make|change|remove|please|hello)\b',
    caseSensitive: false,
  );

  static const _letters = {
    'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٱ': 'ا', 'ى': 'ي', 'ة': 'ه', //
    'ؤ': 'و', 'ئ': 'ي', 'ک': 'ك', 'ی': 'ي',
  };
  static const _masks = {
    '4': 'a', '@': 'a', '3': 'e', '1': 'i', '!': 'i', '0': 'o', //
    '5': 's', r'$': 's', '7': 't', 'а': 'a', 'е': 'e', 'о': 'o', //
    'р': 'p', 'с': 's', 'х': 'x', 'у': 'y', 'і': 'i', 'к': 'k', //
    'α': 'a', 'ο': 'o', 'ε': 'e',
  };
}

/// Lets a reply through a whole word at a time, as long as it keeps the rules.
class SafeWriter {
  final _text = StringBuffer();
  var _sent = 0;

  /// The words that are now safe to show. Throws [ReplyRefused] otherwise.
  String add(String piece) {
    _text.write(piece);
    final all = _text.toString();
    // The last word may be half written: «كس» on its way to «كسكسي».
    final end = all.lastIndexOf(_space) + 1;
    return end > _sent ? _release(all, end) : '';
  }

  /// The end of the reply, checked as a whole.
  String finish() {
    final all = _text.toString();
    if (OfflineSafety.check(all) case final String category) {
      throw ReplyRefused(category);
    }
    final rest = all.substring(_sent);
    _sent = all.length;
    return rest;
  }

  String _release(String all, int end) {
    // A window is enough while writing; it starts at a whole word.
    var start = max(0, _sent - 400);
    if (start > 0) start = all.indexOf(_space, start) + 1;
    if (OfflineSafety.check(all.substring(start, end))
        case final String category) {
      throw ReplyRefused(category);
    }
    final ready = all.substring(_sent, end);
    _sent = end;
    return ready;
  }

  static final _space = RegExp(r'\s');
}

/// The model wrote something the rules refuse: nothing of it is kept.
class ReplyRefused implements Exception {
  const ReplyRefused(this.category);
  final String category;
}
