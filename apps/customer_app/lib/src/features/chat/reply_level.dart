import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// The model picker: who answers and how hard it thinks.
enum ReplyLevel {
  auto('auto', Icons.auto_awesome_rounded),
  fast('fast', Icons.bolt_rounded),
  smart('smart', Icons.psychology_alt_rounded);

  const ReplyLevel(this.apiName, this.icon);
  final String apiName;
  final IconData icon;

  /// Deeper thinking costs more, so it comes with a plan.
  bool get needsPlan => this == smart;

  String label(ChatFlexLocalizations l10n) => switch (this) {
    auto => l10n.levelAuto,
    fast => l10n.levelFast,
    smart => l10n.levelSmart,
  };

  String detail(ChatFlexLocalizations l10n) => switch (this) {
    auto => l10n.levelAutoDetail,
    fast => l10n.levelFastDetail,
    smart => l10n.levelSmartDetail,
  };
}

/// ChatGPT-style model menu. [locked] marks the levels that need a plan.
class ReplyLevelSheet extends StatelessWidget {
  const ReplyLevelSheet({
    super.key,
    required this.selected,
    required this.locked,
    required this.onLevel,
  });

  final ReplyLevel selected;
  final bool locked;
  final ValueChanged<ReplyLevel> onLevel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(
              l10n.levelTitle,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              l10n.levelSubtitle.called,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
          for (final level in ReplyLevel.values)
            ListTile(
              key: ValueKey('level-${level.apiName}'),
              leading: Icon(level.icon, color: ChatFlexColors.orange),
              title: Text(
                level.label(l10n),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(level.detail(l10n)),
              trailing: level == selected
                  ? const Icon(
                      Icons.check_rounded,
                      color: ChatFlexColors.orange,
                    )
                  : level.needsPlan && locked
                  ? const Icon(Icons.lock_outline_rounded, size: 20)
                  : null,
              onTap: () => onLevel(level),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// «تفكير عميق» beside the model picker: one tap turns it on (it glows and
/// says its name), one tap turns it off.
class DeepThinkButton extends StatelessWidget {
  const DeepThinkButton({super.key, required this.on, required this.onTap});

  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Tooltip(
      message: l10n.deepThink,
      child: Semantics(
        button: true,
        toggled: on,
        label: l10n.deepThink,
        child: InkWell(
          key: const ValueKey('deep-think-button'),
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(horizontal: on ? 9 : 6, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: on
                  ? ChatFlexColors.orange.withValues(alpha: .16)
                  : Colors.transparent,
              border: Border.all(
                color: on
                    ? ChatFlexColors.orange.withValues(alpha: .55)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.psychology_rounded,
                  size: 18,
                  color: on ? ChatFlexColors.orange : muted,
                ),
                Flexible(
                  child: on
                      ? Padding(
                          padding: const EdgeInsetsDirectional.only(start: 4),
                          child: Text(
                            l10n.deepThink,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: ChatFlexColors.orange,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
