import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'balance_orb.dart';

/// Behind the balance orb: the numbers. What is left of each plan, use today
/// and over 7 days (bars), where the messages went, and every transaction.
class LedgerSheet extends StatefulWidget {
  const LedgerSheet({super.key, required this.load, this.onWallet});

  final Future<Map<String, dynamic>> Function() load;

  /// Opens the wallet (recharge card, plans, payments).
  final VoidCallback? onWallet;

  @override
  State<LedgerSheet> createState() => _LedgerSheetState();
}

class _LedgerSheetState extends State<LedgerSheet> {
  late Future<Map<String, dynamic>> _data = widget.load();

  static String kindLabel(ChatFlexLocalizations l10n, String? kind) =>
      switch (kind) {
        'message' => l10n.ledgerKindMessage,
        'shop_assistant' => l10n.ledgerKindShop,
        'whatsapp_template' => l10n.ledgerKindWhatsapp,
        'study' => l10n.ledgerKindStudy,
        'image' => l10n.ledgerKindImage,
        'file' => l10n.ledgerKindFile,
        'refund' => l10n.ledgerKindRefund,
        'plan' => l10n.ledgerKindPlan,
        'gift' => l10n.ledgerKindGift,
        'owner' => l10n.ledgerKindOwner,
        'assistant_failed' => l10n.ledgerKindFailed,
        'card' => l10n.ledgerKindCard,
        _ => l10n.ledgerKindOther,
      };

  static IconData kindIcon(String? kind) => switch (kind) {
    'message' => Icons.chat_bubble_outline_rounded,
    'shop_assistant' => Icons.storefront_outlined,
    'whatsapp_template' => Icons.forum_outlined,
    'study' => Icons.school_outlined,
    'image' => Icons.image_outlined,
    'file' => Icons.description_outlined,
    'refund' || 'assistant_failed' => Icons.undo_rounded,
    'plan' => Icons.workspace_premium_outlined,
    'gift' => Icons.card_giftcard_rounded,
    'card' => Icons.credit_card_rounded,
    _ => Icons.tune_rounded,
  };

  String _date(BuildContext context, String? iso, {bool time = false}) {
    final at = DateTime.tryParse(iso ?? '')?.toLocal();
    if (at == null) return '';
    final m = MaterialLocalizations.of(context);
    final day = m.formatShortMonthDay(at);
    return time
        ? '$day · ${m.formatTimeOfDay(TimeOfDay.fromDateTime(at))}'
        : day;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      child: FutureBuilder<Map<String, dynamic>>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l10n.ledgerError, textAlign: TextAlign.center),
                  TextButton(
                    onPressed: () => setState(() => _data = widget.load()),
                    child: Text(l10n.retry),
                  ),
                ],
              ),
            );
          }
          final data = snapshot.data;
          if (data == null) {
            return const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final plans = (data['subscriptions'] as List?) ?? const [];
          final left = plans.isEmpty
              ? null
              : (data['units_remaining'] as num?)?.toInt() ?? 0;
          final total = (data['units_granted'] as num?)?.toInt() ?? 0;
          final days = ((data['days'] as List?) ?? const [])
              .cast<Map<String, dynamic>>();
          final week = days.fold<int>(
            0,
            (sum, d) => sum + ((d['used'] as num?)?.toInt() ?? 0),
          );
          final byKind = ((data['by_kind'] as List?) ?? const [])
              .cast<Map<String, dynamic>>()
              .where((k) => k['kind'] != 'refund')
              .toList();
          final entries = ((data['entries'] as List?) ?? const [])
              .cast<Map<String, dynamic>>();
          final perDay = week / 7;
          final lasts = left != null && left > 0 && perDay >= .5
              ? (left / perDay).floor()
              : null;
          return ListView(
            key: const ValueKey('ledger-sheet'),
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
            children: [
              Row(
                children: [
                  BalanceOrb(left: left, total: total, size: 76),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.ledgerTitle,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          left == null
                              ? l10n.ledgerNoPlan
                              : l10n.ledgerLeftOf(left, total),
                          key: const ValueKey('ledger-left'),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (lasts != null)
                          Text(
                            l10n.ledgerLastsAbout(lasts),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _stat(context, l10n.ledgerToday, data['used_today']),
                  const SizedBox(width: 10),
                  _stat(context, l10n.ledgerWeek, week),
                  const SizedBox(width: 10),
                  _stat(context, l10n.ledgerMonth, data['used_30_days']),
                ],
              ),
              if (days.isNotEmpty) ...[
                const SizedBox(height: 16),
                _bars(context, days),
              ],
              for (final plan in plans.cast<Map<String, dynamic>>())
                _plan(context, plan),
              if (byKind.isNotEmpty) ...[
                _heading(context, l10n.ledgerWhere),
                for (final kind in byKind) _kindRow(context, kind, byKind),
              ],
              _heading(context, l10n.ledgerMoves),
              if (entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    l10n.ledgerEmpty,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              for (final entry in entries) _entry(context, entry),
              if (widget.onWallet != null) ...[
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  key: const ValueKey('ledger-wallet'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
                  onPressed: widget.onWallet,
                  icon: const Icon(Icons.account_balance_wallet_rounded),
                  label: Text(l10n.ledgerRecharge),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 6),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
    ),
  );

  Widget _stat(BuildContext context, String label, Object? value) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: .5),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Text(
              '${(value as num?)?.toInt() ?? 0}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  /// Messages used each of the last 7 days, growing in when the sheet opens.
  Widget _bars(BuildContext context, List<Map<String, dynamic>> days) {
    final scheme = Theme.of(context).colorScheme;
    final most = days.fold<int>(
      1,
      (m, d) =>
          (d['used'] as num? ?? 0).toInt() > m ? (d['used'] as num).toInt() : m,
    );
    final m = MaterialLocalizations.of(context);
    return SizedBox(
      height: 96,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final d in days)
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    '${(d['used'] as num?)?.toInt() ?? 0}',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  TweenAnimationBuilder<double>(
                    tween: Tween(
                      begin: 0,
                      end: ((d['used'] as num?)?.toInt() ?? 0) / most,
                    ),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => Container(
                      height: 4 + 50 * v,
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        gradient: const LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            ChatFlexColors.orangeStrong,
                            Color(0xFFFFB020),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _weekday(m, d['day'] as String?),
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _weekday(MaterialLocalizations m, String? day) {
    final at = DateTime.tryParse(day ?? '');
    if (at == null) return '';
    // narrowWeekdays starts on Sunday; DateTime.weekday is 1 (Mon) … 7 (Sun).
    return m.narrowWeekdays[at.weekday % 7];
  }

  Widget _plan(BuildContext context, Map<String, dynamic> plan) {
    final l10n = context.l10n;
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final left = (plan['units_remaining'] as num?)?.toInt() ?? 0;
    final total = (plan['units_granted'] as num?)?.toInt() ?? 0;
    final fill = BalanceOrb.fill(left, total);
    final voice = (plan['voice_minutes_remaining'] as num?)?.toInt() ?? 0;
    final images = (plan['images_remaining'] as num?)?.toInt() ?? 0;
    final extras = [
      if (voice > 0) l10n.ledgerVoiceMinutes(voice),
      if (images > 0) l10n.ledgerImagesLeft(images),
      l10n.ledgerEndsOn(_date(context, plan['ends_at'] as String?)),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${arabic ? plan['name_ar'] : plan['name_en']}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text('$left / $total', textDirection: TextDirection.ltr),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: fill),
              duration: const Duration(milliseconds: 800),
              builder: (context, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 9,
                color: BalanceOrb.colorFor(fill),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            extras,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _kindRow(
    BuildContext context,
    Map<String, dynamic> kind,
    List<Map<String, dynamic>> all,
  ) {
    final units = (kind['units'] as num?)?.toInt() ?? 0;
    final sum = all.fold<int>(
      0,
      (s, k) => s + ((k['units'] as num?)?.toInt() ?? 0),
    );
    final share = sum <= 0 ? 0.0 : units / sum;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(kindIcon(kind['kind'] as String?), size: 20),
          const SizedBox(width: 10),
          SizedBox(
            width: 120,
            child: Text(
              kindLabel(context.l10n, kind['kind'] as String?),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: share, minHeight: 7),
            ),
          ),
          const SizedBox(width: 10),
          Text('$units', style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _entry(BuildContext context, Map<String, dynamic> entry) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final units = (entry['units'] as num?)?.toInt() ?? 0;
    final kind = entry['kind'] == 'cancel' ? null : entry['reason'] as String?;
    final plan = arabic ? entry['plan_ar'] : entry['plan_en'];
    final title = entry['kind'] == 'cancel'
        ? l10n.ledgerKindCancel
        : kindLabel(l10n, kind);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: CircleAvatar(
        radius: 17,
        backgroundColor: (units >= 0 ? Colors.green : ChatFlexColors.orange)
            .withValues(alpha: .14),
        child: Icon(
          kindIcon(kind),
          size: 18,
          color: units >= 0 ? Colors.green.shade600 : ChatFlexColors.orange,
        ),
      ),
      title: Text(
        plan == null || entry['kind'] == 'consume' ? title : '$title · $plan',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(_date(context, entry['at'] as String?, time: true)),
      trailing: Text(
        units > 0 ? '+$units' : '$units',
        textDirection: TextDirection.ltr,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: units >= 0 ? Colors.green.shade600 : scheme.onSurface,
        ),
      ),
    );
  }
}
