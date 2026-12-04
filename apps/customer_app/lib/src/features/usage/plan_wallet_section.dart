import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// Shows the customer's active plans and lets them apply a recharge card.
class PlanWalletSection extends StatefulWidget {
  const PlanWalletSection({
    super.key,
    required this.load,
    required this.redeem,
  });

  final Future<Map<String, dynamic>> Function() load;

  /// Returns the updated wallet, or null when the card is not valid or used.
  final Future<Map<String, dynamic>?> Function(String code) redeem;

  @override
  State<PlanWalletSection> createState() => _PlanWalletSectionState();
}

class _PlanWalletSectionState extends State<PlanWalletSection> {
  late Future<Map<String, dynamic>> _wallet = widget.load();
  String? _notice;
  bool _noticeIsError = false;

  Future<void> _recharge() async {
    final code = await showDialog<String>(
      context: context,
      builder: (context) => const _CardDialog(),
    );
    if (code == null || !mounted) return;
    final l10n = context.l10n;
    try {
      final wallet = await widget.redeem(code);
      if (!mounted) return;
      setState(() {
        if (wallet == null) {
          _notice = l10n.cardInvalid;
          _noticeIsError = true;
        } else {
          _notice = l10n.cardRedeemed;
          _noticeIsError = false;
          _wallet = Future.value(wallet);
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _notice = l10n.rechargeError;
          _noticeIsError = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return FutureBuilder<Map<String, dynamic>>(
      future: _wallet,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final plans = (data?['subscriptions'] as List?) ?? const [];
        return GlassPanel(
          key: const ValueKey('wallet-card'),
          tint: ChatFlexColors.orange,
          shadow: false,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.account_balance_wallet_rounded,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    l10n.myPlan,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (snapshot.connectionState != ConnectionState.done)
                const LinearProgressIndicator()
              else if (snapshot.hasError)
                Text(l10n.usageLoadError)
              else if (plans.isEmpty)
                Text(l10n.noActivePlan)
              else ...[
                Text(
                  l10n.messagesLeft(data!['units_remaining'] as int),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                for (final plan in plans.cast<Map<String, dynamic>>())
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: const Icon(Icons.workspace_premium_outlined),
                    title: Text(
                      (arabic ? plan['name_ar'] : plan['name_en']) as String,
                    ),
                    subtitle: Text(
                      l10n.planEnds(
                        MaterialLocalizations.of(context).formatMediumDate(
                          DateTime.parse(plan['ends_at'] as String).toLocal(),
                        ),
                      ),
                    ),
                    trailing: Text('${plan['units_remaining']}'),
                  ),
              ],
              if (_notice != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _notice!,
                      style: TextStyle(
                        color: _noticeIsError ? scheme.error : scheme.primary,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('wallet-recharge'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: _recharge,
                icon: const Icon(Icons.credit_card_rounded),
                label: Text(
                  l10n.rechargeCard,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CardDialog extends StatefulWidget {
  const _CardDialog();
  @override
  State<_CardDialog> createState() => _CardDialogState();
}

class _CardDialogState extends State<_CardDialog> {
  final _code = TextEditingController();
  final _form = GlobalKey<FormState>();

  static String _digits(String text) => text
      .replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
        final unit = match[0]!.codeUnitAt(0);
        return '${unit >= 0x6f0 ? unit - 0x6f0 : unit - 0x660}';
      })
      .replaceAll(RegExp(r'[\s-]'), '');

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.rechargeCard),
      content: Form(
        key: _form,
        child: TextFormField(
          key: const ValueKey('card-code'),
          controller: _code,
          autofocus: true,
          keyboardType: TextInputType.number,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: l10n.cardNumber),
          validator: (text) => RegExp(r'^\d{16}$').hasMatch(_digits(text ?? ''))
              ? null
              : l10n.cardInvalid,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, _digits(_code.text));
          },
          child: Text(l10n.redeemCard),
        ),
      ],
    );
  }
}
