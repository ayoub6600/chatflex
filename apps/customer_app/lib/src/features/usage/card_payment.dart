import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'subscribe_sheet.dart';

/// What buying a plan with a bank card needs from the server and the phone.
class CardPayment {
  const CardPayment({
    required this.available,
    required this.plans,
    required this.start,
    required this.status,
    required this.open,
  });

  final Future<bool> Function() available;
  final Future<List<Map<String, dynamic>>> Function() plans;

  /// Returns `id` and `payment_url`, or null when it isn't available.
  final Future<Map<String, dynamic>?> Function(String planCode) start;
  final Future<Map<String, dynamic>> Function(String id) status;

  /// Opens the bank's secure page.
  final Future<bool> Function(Uri url) open;
}

/// Picks a plan, opens the bank's page, then waits for the server to confirm.
/// Returns true once the plan is active.
Future<bool> payWithCard(BuildContext context, CardPayment payment) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final plan = await showDialog<String>(
    context: context,
    builder: (_) => _PlanPicker(plans: payment.plans),
  );
  if (plan == null || !context.mounted) return false;
  Map<String, dynamic>? started;
  try {
    started = await payment.start(plan);
  } catch (_) {
    started = null;
  }
  if (started == null || !context.mounted) {
    messenger?.showSnackBar(
      SnackBar(content: Text(l10n.cardPaymentUnavailable)),
    );
    return false;
  }
  await payment.open(Uri.parse(started['payment_url'] as String));
  if (!context.mounted) return false;
  final paid = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        _PaymentWaiting(check: () => payment.status(started!['id'] as String)),
  );
  return paid == true;
}

class _PlanPicker extends StatefulWidget {
  const _PlanPicker({required this.plans});
  final Future<List<Map<String, dynamic>>> Function() plans;

  @override
  State<_PlanPicker> createState() => _PlanPickerState();
}

class _PlanPickerState extends State<_PlanPicker> {
  late final _plans = widget.plans();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return AlertDialog(
      title: Text(l10n.choosePlan),
      contentPadding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
      content: SizedBox(
        width: 360,
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _plans,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) return Text(l10n.plansLoadError);
            return ListView(
              shrinkWrap: true,
              children: [
                for (final plan in snapshot.data!)
                  ListTile(
                    key: ValueKey('pay-plan-${plan['code']}'),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    title: Text(
                      (arabic ? plan['name_ar'] : plan['name_en']) as String,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      l10n.planAllowance(
                        plan['message_units'] as int,
                        (plan['voice_minutes'] as int?) ?? 0,
                        plan['period_days'] as int,
                      ),
                    ),
                    trailing: Text(
                      l10n.planPriceLyd(
                        SubscribeSheet.dinars(plan['price_minor'] as int),
                      ),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () => Navigator.pop(context, plan['code']),
                  ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
      ],
    );
  }
}

class _PaymentWaiting extends StatefulWidget {
  const _PaymentWaiting({required this.check});
  final Future<Map<String, dynamic>> Function() check;

  @override
  State<_PaymentWaiting> createState() => _PaymentWaitingState();
}

class _PaymentWaitingState extends State<_PaymentWaiting>
    with WidgetsBindingObserver {
  Timer? _timer;
  String _status = 'pending';
  bool _checking = false;
  int _checks = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the bank's page: ask straight away.
    if (state == AppLifecycleState.resumed) _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_checking || _status != 'pending') return;
    _checking = true;
    try {
      final data = await widget.check();
      if (!mounted) return;
      setState(() => _status = data['status'] as String? ?? 'pending');
    } catch (_) {
      // The next tick tries again.
    } finally {
      _checking = false;
      // About ten minutes of waiting, then the customer checks by hand.
      if (++_checks > 150) _timer?.cancel();
    }
    if (_status != 'pending') _timer?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final (icon, color, title, note) = switch (_status) {
      'paid' => (
        Icons.check_circle_rounded,
        Colors.green.shade600,
        l10n.cardPaymentPaid,
        null,
      ),
      'failed' || 'cancelled' => (
        Icons.cancel_rounded,
        scheme.error,
        l10n.cardPaymentFailed,
        null,
      ),
      'needs_review' => (
        Icons.hourglass_bottom_rounded,
        ChatFlexColors.amber,
        l10n.cardPaymentReview,
        null,
      ),
      _ => (
        null,
        scheme.primary,
        l10n.cardPaymentWaiting,
        l10n.cardPaymentWaitingNote,
      ),
    };
    return AlertDialog(
      key: const ValueKey('card-payment-waiting'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          if (icon == null)
            const SizedBox(
              width: 44,
              height: 44,
              child: CircularProgressIndicator(),
            )
          else
            Icon(icon, size: 52, color: color),
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (note != null) ...[
            const SizedBox(height: 8),
            Text(
              note,
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
      actions: [
        if (_status == 'pending')
          TextButton(onPressed: _check, child: Text(l10n.checkAgain)),
        FilledButton(
          onPressed: () => Navigator.pop(context, _status == 'paid'),
          child: Text(l10n.close),
        ),
      ],
    );
  }
}
