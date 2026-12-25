import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// The octopus personality for this chat. The server adds a short
/// instruction for each one on top of the Libyan dialect rules, and keeps
/// the choice on the chat.
enum ChatPersona {
  chat('chat', '🐙'),
  joker('joker', '😄'),
  formal('formal', '💼'),
  sheikh('sheikh', '🧓'),
  teacher('teacher', '📚');

  const ChatPersona(this.apiName, this.emoji);
  final String apiName;
  final String emoji;

  static ChatPersona fromApi(Object? name) => ChatPersona.values.firstWhere(
    (persona) => persona.apiName == name,
    orElse: () => ChatPersona.chat,
  );

  String label(ChatFlexLocalizations l10n) => switch (this) {
    chat => l10n.personaChat,
    joker => l10n.personaJoker,
    formal => l10n.personaFormal,
    sheikh => l10n.personaSheikh,
    teacher => l10n.personaTeacher,
  };

  String hint(ChatFlexLocalizations l10n) => switch (this) {
    chat => l10n.personaChatHint,
    joker => l10n.personaJokerHint,
    formal => l10n.personaFormalHint,
    sheikh => l10n.personaSheikhHint,
    teacher => l10n.personaTeacherHint,
  };
}

/// Picks the octopus personality for the open chat.
class PersonaSheet extends StatelessWidget {
  const PersonaSheet({
    super.key,
    required this.selected,
    required this.onPersona,
  });

  final ChatPersona selected;
  final ValueChanged<ChatPersona> onPersona;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                l10n.personaTitle.called,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Text(
                l10n.personaPerChat,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
            for (final persona in ChatPersona.values)
              ListTile(
                key: ValueKey('persona-${persona.apiName}'),
                selected: persona == selected,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: Text(
                  persona.emoji,
                  style: const TextStyle(fontSize: 26),
                ),
                title: Text(
                  persona.label(l10n),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(persona.hint(l10n)),
                trailing: persona == selected
                    ? const Icon(
                        Icons.check_circle,
                        color: ChatFlexColors.orange,
                      )
                    : null,
                onTap: () {
                  Navigator.pop(context);
                  onPersona(persona);
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Starter prompts in Libyan dialect, a few for each helper.
List<(IconData, String)> startersFor(
  ChatPersona persona,
  ChatFlexLocalizations l10n,
) => switch (persona) {
  ChatPersona.chat => [
    (Icons.wb_sunny_outlined, l10n.suggestionPlan),
    (Icons.edit_note_rounded, l10n.suggestionWrite),
    (Icons.lightbulb_outline_rounded, l10n.suggestionExplain),
    (Icons.storefront_outlined, l10n.suggestionIdeas),
  ],
  ChatPersona.joker => const [
    (Icons.sentiment_very_satisfied_outlined, 'احكيلي نكتة ليبية نظيفة'),
    (Icons.wb_sunny_outlined, 'صباحي ثقيل، فرّحني شوية'),
    (Icons.restaurant_outlined, 'شن نطيب اليوم؟ وجاوبني بخفة دم'),
    (Icons.celebration_outlined, 'اكتبلي تهنئة ظريفة لصاحبي في عرسه'),
  ],
  ChatPersona.formal => const [
    (Icons.mail_outline_rounded, 'اكتبلي إيميل رسمي نطلب فيه إجازة'),
    (Icons.description_outlined, 'صيغلي طلب رسمي لمصرف'),
    (Icons.work_outline_rounded, 'جهزلي سيرة ذاتية مختصرة'),
    (Icons.event_note_outlined, 'اكتبلي محضر اجتماع من النقاط هذي'),
  ],
  ChatPersona.sheikh => const [
    (Icons.favorite_border_rounded, 'نحس روحي ضايق، شن تنصحني؟'),
    (Icons.family_restroom_outlined, 'كيف نصلح بين خوتي المتخاصمين؟'),
    (Icons.format_quote_rounded, 'عطيني مثل ليبي على الصبر وشن معناه'),
    (Icons.self_improvement_outlined, 'كيف نبدا عادة حلوة ونثبت عليها؟'),
  ],
  ChatPersona.teacher => const [
    (Icons.calculate_outlined, 'فهمني الكسور بطريقة ساهلة'),
    (Icons.menu_book_outlined, 'علمني ١٠ كلمات إنجليزي نستعملهم كل يوم'),
    (Icons.science_outlined, 'اشرحلي كيف تخدم الكهربا في الحوش'),
    (Icons.event_note_outlined, 'دير لي جدول مذاكرة للامتحانات'),
  ],
};

/// Ready-made Libyan templates: tap one and it lands in the message box,
/// with the parts in brackets left for the customer to fill.
const libyanTemplates = <(IconData, String, String)>[
  (
    Icons.work_outline_rounded,
    'طلب شغل',
    'اكتبلي رسالة طلب شغل لشركة [اسم الشركة] في [المدينة]، أنا خبرتي [الخبرة] ونبي وظيفة [الوظيفة].',
  ),
  (
    Icons.campaign_outlined,
    'إعلان بيع',
    'اكتبلي إعلان بيع قصير وجذاب لـ [السلعة]، حالتها [الحالة]، السوم [السعر] دينار، في [المدينة].',
  ),
  (
    Icons.celebration_outlined,
    'تهنئة',
    'اكتبلي تهنئة حلوة بالليبي لـ [الشخص] بمناسبة [المناسبة: عيد، عرس، نجاح، مولود].',
  ),
  (
    Icons.report_outlined,
    'شكوى',
    'اكتبلي شكوى محترمة لـ [الجهة أو الشركة] على [المشكلة]، صارت من [المدة].',
  ),
  (
    Icons.restaurant_outlined,
    'طبخة',
    'عطيني طريقة [الطبخة: بازين، كسكسي، مبكبكة، عصبان] لـ [عدد الناس] أشخاص بالمقادير.',
  ),
  (
    Icons.description_outlined,
    'سيرة ذاتية',
    'ساعدني نكتب سيرة ذاتية (CV): اسمي [الاسم]، درست [الدراسة]، وخدمت في [الخبرة].',
  ),
  (
    Icons.account_balance_wallet_outlined,
    'ميزانية الشهر',
    'دخلي في الشهر [المبلغ] دينار ومصاريفي [المصاريف]. قسّملي ميزانية ونوفر شوية.',
  ),
  (
    Icons.handshake_outlined,
    'رسالة رسمية',
    'اكتبلي رسالة رسمية لـ [الجهة] نطلب فيها [الطلب]، بأسلوب محترم وقصير.',
  ),
];

/// One example on the welcome screen. [send] examples go straight away;
/// the others land in the message box for the customer to finish.
class WelcomeExample {
  const WelcomeExample(
    this.icon,
    this.title,
    this.prompt, {
    this.subtitle,
    this.send = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String prompt;
  final bool send;
}

/// The welcome examples for a helper: what ChatFlex is good at, in the
/// customer's own words.
List<WelcomeExample> welcomeExamplesFor(
  ChatPersona persona,
  ChatFlexLocalizations l10n,
) => switch (persona) {
  ChatPersona.chat => [
    const WelcomeExample(
      Icons.brush_rounded,
      'ارسملي صورة',
      'ارسملي صورة قطوس يشرب في الشاهي في المدينة القديمة بطرابلس',
      subtitle: 'قطوس يشرب في الشاهي بطرابلس',
    ),
    WelcomeExample(
      Icons.edit_note_rounded,
      'اكتبلي رسالة',
      '${l10n.suggestionWrite} ',
      subtitle: 'رسمية، تهنئة، أو طلب شغل',
      send: false,
    ),
    const WelcomeExample(
      Icons.lightbulb_outline_rounded,
      'فسّرلي',
      'فسّرلي كيف يخدم الذكاء الاصطناعي بطريقة ساهلة',
      subtitle: 'كيف يخدم الذكاء الاصطناعي',
    ),
    WelcomeExample(
      Icons.storefront_outlined,
      'فكرة مشروع',
      l10n.suggestionIdeas,
      subtitle: 'مشاريع صغيرة تنفع في ليبيا',
    ),
    const WelcomeExample(
      Icons.restaurant_outlined,
      'شن نطيب اليوم؟',
      'عطيني طريقة البازين بالمقادير لـ ٤ أشخاص',
      subtitle: 'بازين بالمقادير لـ ٤ أشخاص',
    ),
  ],
  _ => [
    for (final (icon, text) in startersFor(persona, l10n))
      WelcomeExample(icon, text, text),
  ],
};

/// A few quick questions under the four main cards; each goes straight away.
const homeExamples = [
  WelcomeExample(
    Icons.restaurant_outlined,
    'شن نطيب اليوم؟',
    'شن نطيب اليوم؟ عطيني فكرة طبخة ليبية ساهلة بالمقادير',
  ),
  WelcomeExample(
    Icons.edit_note_rounded,
    'اكتبلي رسالة',
    'اكتبلي رسالة رسمية بخصوص ',
    send: false,
  ),
  WelcomeExample(
    Icons.storefront_outlined,
    'فكرة مشروع',
    'عطيني 3 أفكار مشاريع صغيرة تنفع في ليبيا',
  ),
];

/// The first screen: the four things people come for (voice, pictures,
/// study, the camera) and a line of quick questions. Writing is the box
/// below; everything else is in «+» and the side menu.
class HomeActions extends StatelessWidget {
  const HomeActions({
    super.key,
    required this.onVoice,
    required this.onDraw,
    required this.onStudy,
    required this.onSnap,
    required this.examples,
    required this.onExample,
  });

  final VoidCallback onVoice;
  final VoidCallback onDraw;
  final VoidCallback onStudy;
  final VoidCallback onSnap;
  final List<WelcomeExample> examples;
  final ValueChanged<WelcomeExample> onExample;

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    String t(String arabic, String english) => ar ? arabic : english;
    final cards = [
      WelcomeCard(
        key: const ValueKey('home-voice'),
        icon: Icons.graphic_eq_rounded,
        title: t('كلّمني بصوتك', 'Talk to me'),
        subtitle: t('مكالمة بالليبي', 'A voice call'),
        highlight: true,
        onTap: onVoice,
      ),
      WelcomeCard(
        key: const ValueKey('home-draw'),
        icon: Icons.brush_rounded,
        title: t('ارسملي صورة', 'Draw a picture'),
        subtitle: t('اوصفها ونرسمها', 'Describe it, I draw it'),
        onTap: onDraw,
      ),
      WelcomeCard(
        key: const ValueKey('home-study'),
        icon: Icons.school_rounded,
        title: t('ساعدني ندرس', 'Help me study'),
        subtitle: t('شرح وامتحانات', 'Lessons and exams'),
        onTap: onStudy,
      ),
      WelcomeCard(
        key: const ValueKey('starter-snap'),
        icon: Icons.center_focus_strong_rounded,
        title: context.l10n.snapTitle,
        subtitle: t('فاتورة، دواء، ورقة', 'A bill, a label, a page'),
        onTap: onSnap,
      ),
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        children: [
          for (var i = 0; i < cards.length; i += 2) ...[
            Row(
              children: [
                Expanded(child: cards[i]),
                const SizedBox(width: 10),
                Expanded(child: cards[i + 1]),
              ],
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final (index, example) in examples.indexed)
                _QuickQuestion(
                  key: ValueKey('welcome-example-$index'),
                  example: example,
                  onTap: () => onExample(example),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A small pill; it grows with the text, so Arabic letters are never cut.
class _QuickQuestion extends StatelessWidget {
  const _QuickQuestion({super.key, required this.example, required this.onTap});

  final WelcomeExample example;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer.withValues(alpha: .7),
      shape: StadiumBorder(
        side: BorderSide(color: scheme.onSurface.withValues(alpha: .09)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(example.icon, size: 17, color: ChatFlexColors.orange),
              const SizedBox(width: 6),
              Text(
                example.title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The welcome cards in two neat columns, like the big chat apps.
class WelcomeCards extends StatelessWidget {
  const WelcomeCards({
    super.key,
    required this.examples,
    required this.onExample,
    this.leading,
  });

  final List<WelcomeExample> examples;
  final ValueChanged<WelcomeExample> onExample;

  /// An extra card before the examples (the camera «افهملي» card).
  final Widget? leading;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth.isFinite
          ? constraints.maxWidth.clamp(0, 560).toDouble()
          : 360.0;
      final columns = width >= 520 ? 3 : 2;
      final cardWidth = (width - 10 * (columns - 1)) / columns;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        alignment: WrapAlignment.center,
        children: [
          if (leading != null) SizedBox(width: cardWidth, child: leading),
          for (final (index, example) in examples.indexed)
            SizedBox(
              width: cardWidth,
              child: WelcomeCard(
                key: ValueKey('welcome-example-$index'),
                icon: example.icon,
                title: example.title,
                subtitle: example.subtitle,
                onTap: () => onExample(example),
              ),
            ),
        ],
      );
    },
  );
}

class WelcomeCard extends StatelessWidget {
  const WelcomeCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.highlight = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: highlight
          ? ChatFlexColors.orange.withValues(alpha: .12)
          : scheme.surfaceContainer.withValues(alpha: .7),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: highlight
              ? ChatFlexColors.orange.withValues(alpha: .55)
              : scheme.onSurface.withValues(alpha: .09),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: ChatFlexColors.orange),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  height: 1.35,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
