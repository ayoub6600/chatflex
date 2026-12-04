import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'card_payment.dart';
import 'invite_page.dart';
import 'lypay_page.dart';
import 'payment_history_page.dart';
import 'plan_wallet_section.dart';

/// The wallet on its own: the plan, what's left, a recharge card, and paying
/// for a plan with a bank card, one tap from the top bar.
class WalletSheet extends StatefulWidget {
  const WalletSheet({
    super.key,
    required this.wallet,
    required this.redeem,
    this.onPlans,
    this.cardPayment,
    this.lypay,
    this.history,
    this.referral,
  });

  final Future<Map<String, dynamic>> Function() wallet;
  final Future<Map<String, dynamic>?> Function(String code) redeem;

  /// Opens the plans and prices.
  final VoidCallback? onPlans;

  /// Paying for a plan by bank card (Moamalat), when the server offers it.
  final CardPayment? cardPayment;

  /// Paying for a plan by bank transfer (LYPay) with a receipt the owner checks.
  final LypayTransfer? lypay;

  /// Past plans and payments.
  final Future<List<Map<String, dynamic>>> Function()? history;

  /// Invite a friend: both get free messages on the friend's first payment.
  final ReferralAccess? referral;

  @override
  State<WalletSheet> createState() => _WalletSheetState();
}

class _WalletSheetState extends State<WalletSheet> {
  late final Future<bool> _cardAvailable =
      widget.cardPayment?.available().catchError((_) => false) ??
      Future.value(false);
  late final Future<bool> _transferAvailable =
      widget.lypay
          ?.load()
          .then(
            (info) => info['available'] == true || info['open_request'] != null,
          )
          .catchError((_) => false) ??
      Future.value(false);
  int _walletVersion = 0;

  Future<void> _payByTransfer() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LypayPage(transfer: widget.lypay!),
      ),
    );
    if (mounted) setState(() => _walletVersion++);
  }

  Future<void> _payByCard() async {
    final paid = await payWithCard(context, widget.cardPayment!);
    if (paid && mounted) setState(() => _walletVersion++);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final rounded = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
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
            PlanWalletSection(
              key: ValueKey('wallet-$_walletVersion'),
              load: widget.wallet,
              redeem: widget.redeem,
            ),
            FutureBuilder<bool>(
              future: _cardAvailable,
              builder: (context, snapshot) {
                if (snapshot.data != true) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('wallet-pay-card'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(60),
                      shape: rounded,
                    ),
                    onPressed: _payByCard,
                    icon: const Icon(Icons.account_balance_rounded),
                    label: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.payByCard,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          l10n.payByCardHint,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            FutureBuilder<bool>(
              future: _transferAvailable,
              builder: (context, snapshot) {
                if (snapshot.data != true) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('wallet-pay-transfer'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(60),
                      shape: rounded,
                    ),
                    onPressed: _payByTransfer,
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.payByTransfer,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          l10n.payByTransferHint,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (widget.referral != null) ...[
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                key: const ValueKey('wallet-invite'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: rounded,
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => InvitePage(access: widget.referral!),
                  ),
                ),
                icon: const Icon(Icons.card_giftcard_rounded),
                label: Text(l10n.inviteFriends),
              ),
            ],
            if (widget.history != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('wallet-history'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: rounded,
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PaymentHistoryPage(load: widget.history!),
                  ),
                ),
                icon: const Icon(Icons.receipt_long_rounded),
                label: Text(l10n.paymentHistory),
              ),
            ],
            if (widget.onPlans != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('wallet-see-plans'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: rounded,
                ),
                onPressed: widget.onPlans,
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
