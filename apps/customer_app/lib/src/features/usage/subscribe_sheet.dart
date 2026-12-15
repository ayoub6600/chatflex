import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'plan_wallet_section.dart';

/// Shown when the free messages run out: the dinar plans, and where to enter
/// a recharge card so the customer can keep chatting.
class SubscribeSheet extends StatefulWidget {
  const SubscribeSheet({
    super.key,
    required this.plans,
    required this.wallet,
    required this.redeem,
    this.onInvite,
  });

  final Future<List<Map<String, dynamic>>> Function() plans;
  final Future<Map<String, dynamic>> Function() wallet;
  final Future<Map<String, dynamic>?> Function(String code) redeem;

  /// Opens "invite a friend", the free way to more messages.
  final VoidCallback? onInvite;

  /// Formats a price in thousandths of a dinar, e.g. 15000 → "15", 2500 → "2.5".
  static String dinars(int minor) {
    final whole = minor ~/ 1000;
    final rest = minor % 1000;
    if (rest == 0) return '$whole';
    final fraction = rest
        .toString()
        .padLeft(3, '0')
        .replaceAll(RegExp(r'0+$'), '');
    return '$whole.$fraction';
  }

  @override
  State<SubscribeSheet> createState() => _SubscribeSheetState();
}

class _SubscribeSheetState extends State<SubscribeSheet> {
  late Future<List<Map<String, dynamic>>> _plans = widget.plans();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              Icons.workspace_premium_outlined,
              size: 40,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 8),
            Text(
              l10n.subscribeTitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(l10n.subscribeBody, textAlign: TextAlign.center),
            if (widget.onInvite != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('subscribe-invite'),
                onPressed: widget.onInvite,
                icon: const Icon(Icons.card_giftcard_rounded),
                label: Text(l10n.inviteForFreeMessages),
              ),
            ],
            const SizedBox(height: 16),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _plans,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return TextButton(
                    onPressed: () => setState(() => _plans = widget.plans()),
                    child: Text(l10n.plansLoadError),
                  );
                }
                return Column(
                  children: [
                    for (final plan in snapshot.data!)
                      Card(
                        key: ValueKey('plan-${plan['code']}'),
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(
                            (arabic ? plan['name_ar'] : plan['name_en'])
                                as String,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            l10n.planAllowance(
                                  plan['message_units'] as int,
                                  (plan['voice_minutes'] as int?) ?? 0,
                                  plan['period_days'] as int,
                                ) +
                                switch ((plan['image_count'] as int?) ?? 0) {
                                  0 => '',
                                  final n =>
                                    arabic ? ' · $n صورة' : ' · $n pictures',
                                },
                          ),
                          trailing: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                l10n.planPriceLyd(
                                  SubscribeSheet.dinars(
                                    plan['price_minor'] as int,
                                  ),
                                ),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: theme.colorScheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              // The same price in dollars at today's rate.
                              if (plan['price_usd'] case final num usd)
                                Text(
                                  '≈ USD ${usd.toStringAsFixed(2)}',
                                  key: ValueKey('plan-usd-${plan['code']}'),
                                  textDirection: TextDirection.ltr,
                                  style: theme.textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Text(l10n.subscribeHowTo, style: theme.textTheme.bodySmall),
            const Divider(height: 24),
            PlanWalletSection(load: widget.wallet, redeem: widget.redeem),
          ],
        ),
      ),
    );
  }
}
