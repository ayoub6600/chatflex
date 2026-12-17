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
                l10n.personaTitle,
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
