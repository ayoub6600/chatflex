import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

/// Dinar thousandths as "25 د.ل" / "12.5 د.ل".
String dinars(int minor) {
  final whole = minor ~/ 1000;
  final rest = (minor % 1000)
      .toString()
      .padLeft(3, '0')
      .replaceAll(RegExp(r'0+$'), '');
  return rest.isEmpty ? '$whole د.ل' : '$whole.$rest د.ل';
}

/// An order one of our own apps prepared. Nothing is ordered until the
/// person taps «تأكيد».
class OfferCard extends StatefulWidget {
  const OfferCard({super.key, required this.api, required this.quote});

  final ChatFlexApiClient api;
  final Map<String, dynamic> quote;

  @override
  State<OfferCard> createState() => _OfferCardState();
}

class _OfferCardState extends State<OfferCard> {
  bool _busy = false;
  String? _ordered;
  bool _failed = false;

  /// The app's own reason, such as «عندك رحلة مفتوحة».
  String? _reason;

  Future<void> _confirm() async {
    final id = widget.quote['id'];
    if (id is! int || _busy) return;
    setState(() => _busy = true);
    try {
      final order = await widget.api.confirmQuote(id);
      if (!mounted) return;
      setState(() => _ordered = '${order['summary'] ?? ''}'.trim());
    } catch (error) {
      final data = error is DioException ? error.response?.data : null;
      final reason = data is Map ? data['message_ar'] : null;
      if (mounted) {
        setState(() {
          _failed = true;
          _reason = reason is String && reason.isNotEmpty ? reason : null;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final quote = widget.quote;
    final lines = (quote['lines'] as List? ?? const []).whereType<Map>();
    final total = quote['total_minor'];
    final payment = '${quote['payment'] ?? ''}';
    return Container(
      key: const ValueKey('offer-card'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      constraints: const BoxConstraints(maxWidth: 420),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .6),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ChatFlexColors.orange.withValues(alpha: .5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${quote['app_name'] ?? ''}',
            style: theme.textTheme.titleMedium,
          ),
          if ('${quote['summary'] ?? ''}'.isNotEmpty)
            Text('${quote['summary']}', style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          for (final line in lines)
            Row(
              children: [
                Expanded(child: Text('${line['qty'] ?? 1}× ${line['title']}')),
                if (line['price_minor'] is int)
                  Text(dinars(line['price_minor'] as int)),
              ],
            ),
          const Divider(),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.offerTotal,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (total is int)
                Text(
                  dinars(total),
                  key: const ValueKey('offer-total'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
            ],
          ),
          if (payment.isNotEmpty)
            Text(payment, style: theme.textTheme.bodySmall),
          const SizedBox(height: 10),
          if (_ordered != null)
            Text(
              _ordered!.isEmpty
                  ? l10n.offerOrdered
                  : '${l10n.offerOrdered} $_ordered',
              key: const ValueKey('offer-ordered'),
            )
          else if (_failed)
            Text(
              _reason ?? l10n.offerFailed,
              key: const ValueKey('offer-failed'),
            )
          else
            FilledButton(
              key: const ValueKey('offer-confirm'),
              onPressed: _busy ? null : _confirm,
              child: _busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.offerConfirm),
            ),
        ],
      ),
    );
  }
}
