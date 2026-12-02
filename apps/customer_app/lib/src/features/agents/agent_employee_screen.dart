import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

class AgentEmployeeScreen extends StatelessWidget {
  const AgentEmployeeScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.l10n.aiEmployee),
      actions: const [LanguageMenu()],
    ),
    body: ListView(
      padding: EdgeInsets.all(16),
      children: [
        ChatFlexMark(size: 64),
        SizedBox(height: 18),
        Text(
          context.l10n.agentTitle,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        SizedBox(height: 8),
        Text(
          context.l10n.agentIntro,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.55,
          ),
        ),
        SizedBox(height: 24),
        _AgentCapability(
          icon: Icons.chat_outlined,
          title: context.l10n.whatsappBusiness,
          subtitle: context.l10n.whatsappHint,
        ),
        _AgentCapability(
          icon: Icons.schedule_outlined,
          title: context.l10n.scheduling,
          subtitle: context.l10n.schedulingHint,
        ),
        _AgentCapability(
          icon: Icons.call_outlined,
          title: context.l10n.voiceCalls,
          subtitle: context.l10n.voiceCallsHint,
        ),
        _AgentCapability(
          icon: Icons.hub_outlined,
          title: context.l10n.mcpTools,
          subtitle: context.l10n.mcpToolsHint,
        ),
        SizedBox(height: 22),
        FilledButton.icon(
          onPressed: () => ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(context.l10n.agentPlanned))),
          icon: Icon(Icons.add_rounded),
          label: Text(context.l10n.createDemoAgent),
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
    margin: EdgeInsets.only(bottom: 10),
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
      title: Text(title, style: TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle),
    ),
  );
}
