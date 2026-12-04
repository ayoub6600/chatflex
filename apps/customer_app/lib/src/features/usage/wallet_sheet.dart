import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'plan_wallet_section.dart';

/// The wallet on its own: the plan, what's left, and the recharge card,
/// one tap from the top bar.
class WalletSheet extends StatelessWidget {
  const WalletSheet({
    super.key,
    required this.wallet,
    required this.redeem,
    this.onPlans,
  });

  final Future<Map<String, dynamic>> Function() wallet;
  final Future<Map<String, dynamic>?> Function(String code) redeem;

  /// Opens the plans and prices.
  final VoidCallback? onPlans;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.walletTitle,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.walletIntro,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            PlanWalletSection(load: wallet, redeem: redeem),
            if (onPlans != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('wallet-see-plans'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: onPlans,
                icon: const Icon(Icons.sell_outlined),
                label: Text(l10n.seePlans),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
