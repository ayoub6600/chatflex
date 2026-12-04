import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// What kind of helper the octopus is for this chat. The server adds a short
/// instruction for each one on top of the Libyan dialect rules.
enum ChatPersona {
  chat('chat', Icons.chat_bubble_outline_rounded),
  translator('translator', Icons.translate_rounded),
  teacher('teacher', Icons.school_outlined),
  trader('trader', Icons.storefront_outlined);

  const ChatPersona(this.apiName, this.icon);
  final String apiName;
  final IconData icon;

  String label(ChatFlexLocalizations l10n) => switch (this) {
    chat => l10n.personaChat,
    translator => l10n.personaTranslator,
    teacher => l10n.personaTeacher,
    trader => l10n.personaTrader,
  };

  String hint(ChatFlexLocalizations l10n) => switch (this) {
    chat => l10n.personaChatHint,
    translator => l10n.personaTranslatorHint,
    teacher => l10n.personaTeacherHint,
    trader => l10n.personaTraderHint,
  };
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
  ChatPersona.translator => const [
    (Icons.translate_rounded, 'ترجملي للإنجليزي: نبي نحجز موعد عند الطبيب'),
    (Icons.mail_outline_rounded, 'ترجم الإيميل هذا للعربي وفهمني شن يبوا'),
    (Icons.record_voice_over_outlined, 'كيف نقول «شن الجو» بالإنجليزي؟'),
    (Icons.flight_outlined, 'عطيني جمل نحتاجها في المطار بالإنجليزي'),
  ],
  ChatPersona.teacher => const [
    (Icons.calculate_outlined, 'فهمني الكسور بطريقة ساهلة'),
    (Icons.menu_book_outlined, 'علمني ١٠ كلمات إنجليزي نستعملهم كل يوم'),
    (Icons.science_outlined, 'اشرحلي كيف تخدم الكهربا في الحوش'),
    (Icons.event_note_outlined, 'دير لي جدول مذاكرة للامتحانات'),
  ],
  ChatPersona.trader => const [
    (Icons.sell_outlined, 'اكتبلي إعلان بيع لتليفون مستعمل على فيسبوك'),
    (Icons.price_change_outlined, 'كيف نسعّر سلعة جايبتها من تركيا بالدينار؟'),
    (Icons.support_agent_outlined, 'رد على زبون يقول السوم غالي'),
    (Icons.trending_up_rounded, 'عطيني أفكار باش نزيد مبيعات محلي'),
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

/// The sheet behind the helper button: pick a helper or a ready template.
class PersonaSheet extends StatelessWidget {
  const PersonaSheet({
    super.key,
    required this.selected,
    required this.onPersona,
    required this.onTemplate,
  });

  final ChatPersona selected;
  final ValueChanged<ChatPersona> onPersona;
  final ValueChanged<String> onTemplate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(
          l10n.personaTitle,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        for (final persona in ChatPersona.values)
          ListTile(
            key: ValueKey('persona-${persona.apiName}'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: Icon(
              persona.icon,
              color: persona == selected ? ChatFlexColors.orange : null,
            ),
            title: Text(persona.label(l10n)),
            subtitle: Text(persona.hint(l10n)),
            trailing: persona == selected
                ? const Icon(
                    Icons.check_circle_rounded,
                    color: ChatFlexColors.orange,
                  )
                : null,
            onTap: () => onPersona(persona),
          ),
        const SizedBox(height: 16),
        Text(
          l10n.templatesTitle,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (index, (icon, title, text)) in libyanTemplates.indexed)
              ActionChip(
                key: ValueKey('template-$index'),
                avatar: Icon(icon, size: 18, color: ChatFlexColors.orange),
                label: Text(title),
                backgroundColor: scheme.surfaceContainer.withValues(alpha: .55),
                shape: const StadiumBorder(),
                onPressed: () => onTemplate(text),
              ),
          ],
        ),
      ],
    );
  }
}
