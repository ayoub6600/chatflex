import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'subscribe_sheet.dart';

/// Every plan the customer got and every payment still pending or refused,
/// newest first.
class PaymentHistoryPage extends StatefulWidget {
  const PaymentHistoryPage({super.key, required this.load});

  final Future<List<Map<String, dynamic>>> Function() load;

  @override
  State<PaymentHistoryPage> createState() => _PaymentHistoryPageState();
}

class _PaymentHistoryPageState extends State<PaymentHistoryPage> {
  late Future<List<Map<String, dynamic>>> _items = widget.load();

  String _source(ChatFlexLocalizations l10n, String? source) =>
      switch (source) {
        'moamalat' => l10n.historyByCard,
        'lypay' => l10n.historyByTransfer,
        'card' => l10n.historyByRechargeCard,
        'referral' => l10n.historyReferralGift,
        _ => l10n.historyByOwner,
      };

  (String, Color) _status(
    ChatFlexLocalizations l10n,
    ColorScheme scheme,
    String? status,
  ) => switch (status) {
    'active' => (l10n.historyActive, Colors.green.shade600),
    'ended' => (l10n.historyEnded, scheme.onSurfaceVariant),
    'paid' || 'approved' => (l10n.historyActive, Colors.green.shade600),
    'pending' || 'sent' => (l10n.historyPending, ChatFlexColors.orange),
    'needs_review' => (l10n.historyPending, ChatFlexColors.orange),
    'rejected' => (l10n.historyRejected, scheme.error),
    _ => (l10n.historyFailed, scheme.error),
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(title: Text(l10n.paymentHistory)),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l10n.requestFailed),
                  TextButton(
                    onPressed: () => setState(() => _items = widget.load()),
                    child: Text(l10n.retry),
                  ),
                ],
              ),
            );
          }
          final items = snapshot.data;
          if (items == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (items.isEmpty) {
            return Center(
              key: const ValueKey('history-empty'),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  l10n.historyEmpty,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final item = items[index];
              final (label, color) = _status(
                l10n,
                theme.colorScheme,
                item['status'] as String?,
              );
              final at = DateTime.tryParse(item['at'] as String? ?? '');
              final amount = (item['amount_minor'] as num?)?.toInt() ?? 0;
              final note = item['note'] as String?;
              return GlassPanel(
                key: ValueKey('history-${item['id']}'),
                borderRadius: BorderRadius.circular(18),
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (arabic ? item['name_ar'] : item['name_en'])
                                    as String? ??
                                '',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              _source(l10n, item['source'] as String?),
                              if (at != null)
                                MaterialLocalizations.of(context)
                                    .formatShortDate(at.toLocal()),
                            ].join(' · '),
                            style: theme.textTheme.bodySmall,
                          ),
                          if (note != null && note.isNotEmpty)
                            Text(
                              note,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          amount == 0
                              ? l10n.historyFree
                              : l10n.planPriceLyd(
                                  SubscribeSheet.dinars(amount),
                                ),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: color,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
