import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

class AgentEmployeeScreen extends StatelessWidget {
  const AgentEmployeeScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('الموظف الذكي')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const ChatFlexMark(size: 64),
        const SizedBox(height: 18),
        Text(
          'أنشئ موظفًا يتعلم شغلك',
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          'تحدد دوره، الصلاحيات، القنوات، ومتى يحتاج موافقتك. هذه شاشة تخطيط محلية؛ لا يوجد اتصال فعلي بواتساب أو الهاتف.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 24),
        const _AgentCapability(
          icon: Icons.chat_outlined,
          title: 'واتساب للأعمال',
          subtitle: 'يرد ويرسل فقط ضمن القوالب والصلاحيات التي تعتمدها.',
        ),
        const _AgentCapability(
          icon: Icons.schedule_outlined,
          title: 'متابعة وجدولة',
          subtitle: 'يتابع المهام ويذكرك، مع ساعات هدوء وإيقاف فوري.',
        ),
        const _AgentCapability(
          icon: Icons.call_outlined,
          title: 'مكالمات صوتية',
          subtitle: 'اتصال عبر مزوّد Telephony رسمي، بموافقة وإفصاح وسجل كامل.',
        ),
        const _AgentCapability(
          icon: Icons.hub_outlined,
          title: 'MCP وأدوات اللابتوب',
          subtitle: 'يرتبط بأدوات محددة من تطبيق سطح المكتب دون صلاحية مفتوحة.',
        ),
        const SizedBox(height: 22),
        FilledButton.icon(
          onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'سيبدأ البناء الفعلي لهذه الميزة بعد المسار المدفوع الأول.',
              ),
            ),
          ),
          icon: const Icon(Icons.add_rounded),
          label: const Text('إنشاء موظف تجريبي'),
        ),
      ],
    ),
  );
}

class _AgentCapability extends StatelessWidget {
  const _AgentCapability({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 10),
    child: ListTile(
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: ChatFlexColors.orange.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, color: ChatFlexColors.orangeStrong),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle),
    ),
  );
}
