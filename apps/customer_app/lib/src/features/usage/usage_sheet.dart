import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'plan_wallet_section.dart';

class UsageSheet extends StatefulWidget {
  const UsageSheet({
    super.key,
    this.usage,
    this.reload,
    this.wallet,
    this.redeem,
    this.showPayments = true,
  });
  final Future<Map<String, dynamic>>? usage;
  final Future<Map<String, dynamic>> Function()? reload;
  final Future<Map<String, dynamic>> Function()? wallet;
  final Future<Map<String, dynamic>?> Function(String code)? redeem;

  /// Off in the iPhone app, which may not mention other ways to pay.
  final bool showPayments;

  @override
  State<UsageSheet> createState() => _UsageSheetState();
}

class _UsageSheetState extends State<UsageSheet> {
  late Future<Map<String, dynamic>>? _usage = widget.usage;

  String _period(BuildContext context, Map<String, dynamic>? data) {
    final start = DateTime.tryParse(data?['period_start'] as String? ?? '');
    final end = DateTime.tryParse(data?['period_end'] as String? ?? '');
    if (start == null || end == null) return context.l10n.currentUtcWeek;
    final dates = MaterialLocalizations.of(context);
    return '${dates.formatCompactDate(start)} — ${dates.formatCompactDate(end.subtract(Duration(days: 1)))} · UTC';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<Map<String, dynamic>>(
      future: _usage,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final daily = data?['daily_requests'];
        final dailyActive =
            daily is Map &&
            daily['applies'] == true &&
            daily['used'] is int &&
            daily['limit'] is int &&
            (daily['limit'] as int) > 0;
        final dailyUsed = dailyActive ? daily['used'] as int : 0;
        final dailyLimit = dailyActive ? daily['limit'] as int : 1;
        return SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.fromLTRB(24, 4, 24, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.yourUsage,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (widget.reload != null)
                        IconButton(
                          tooltip: context.l10n.refreshUsage,
                          onPressed:
                              snapshot.connectionState ==
                                  ConnectionState.waiting
                              ? null
                              : () => setState(() {
                                  _usage = widget.reload!();
                                }),
                          icon: Icon(Icons.refresh),
                        ),
                    ],
                  ),
                  Text(
                    _period(context, data),
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  SizedBox(height: 8),
                  Text(
                    context.l10n.usageIntro,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  SizedBox(height: 20),
                  // The wallet comes first: it's what people open this for.
                  if (widget.wallet != null && widget.redeem != null) ...[
                    PlanWalletSection(
                      load: widget.wallet!,
                      redeem: widget.redeem!,
                    ),
                    SizedBox(height: 24),
                  ],
                  if (_usage == null)
                    Text(context.l10n.usageSignIn)
                  else if (snapshot.hasError)
                    Text(context.l10n.usageLoadError)
                  else if (!snapshot.hasData)
                    LinearProgressIndicator(),
                  Center(
                    child: Semantics(
                      label: data == null
                          ? context.l10n.usageUnavailable
                          : dailyActive
                          ? context.l10n.dailyAttemptCount(
                              dailyUsed,
                              dailyLimit,
                            )
                          : context.l10n.weeklyReplyCount(
                              data['completed_replies'] as Object,
                            ),
                      child: SizedBox(
                        width: 112,
                        height: 112,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (dailyActive)
                              Positioned.fill(
                                child: CircularProgressIndicator(
                                  value: (dailyUsed / dailyLimit).clamp(
                                    0.0,
                                    1.0,
                                  ),
                                  strokeWidth: 8,
                                  backgroundColor: scheme.outline.withValues(
                                    alpha: .18,
                                  ),
                                ),
                              )
                            else
                              Positioned.fill(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      width: 8,
                                      color: scheme.outline.withValues(
                                        alpha: .18,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  data == null
                                      ? '—'
                                      : dailyActive
                                      ? '$dailyUsed/$dailyLimit'
                                      : '${data['completed_replies']}',
                                  style: TextStyle(
                                    fontSize: 30,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (dailyActive)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(context.l10n.dailyTrialRequests),
                      ),
                    ),
                  SizedBox(height: 24),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.today_outlined),
                    title: Text(context.l10n.weeklyReplies),
                    trailing: Text(
                      data == null
                          ? context.l10n.notAvailableYet
                          : '${data['completed_replies']}',
                    ),
                  ),
                  if (data != null)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.data_usage),
                      title: Text(context.l10n.providerTokens),
                      subtitle: Text(
                        context.l10n.measuredRepliesHint(
                          data['measured_replies'] as Object,
                        ),
                      ),
                      trailing: Text(
                        data['input_tokens'] == null
                            ? context.l10n.unavailableFeminine
                            : '${(data['input_tokens'] as int) + (data['output_tokens'] as int)}',
                      ),
                    ),
                  if (data != null && data['input_tokens'] != null)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          Chip(
                            label: Text(
                              context.l10n.inputTokens(
                                data['input_tokens'] as Object,
                              ),
                            ),
                          ),
                          Chip(
                            label: Text(
                              context.l10n.outputTokens(
                                data['output_tokens'] as Object,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.calendar_month_outlined),
                    title: Text(context.l10n.planLimit),
                    trailing: Text(context.l10n.notAvailableYet),
                  ),
                  if (data?['daily_requests'] is Map) ...[
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(context.l10n.dailyTrialRequests),
                      subtitle: Text(
                        (data!['daily_requests'] as Map)['applies'] == true
                            ? context.l10n.trialLimitsNote
                            : context.l10n.dailyTrialInactive,
                      ),
                    ),
                    if ((data['daily_requests'] as Map)['applies'] == true)
                      Text(
                        context.l10n.dailyAttemptCount(
                          (data['daily_requests'] as Map)['used'] as int,
                          (data['daily_requests'] as Map)['limit'] as int,
                        ),
                      ),
                    if ((data['daily_requests'] as Map)['applies'] == true &&
                        (((data['daily_requests'] as Map)['bonus'] as num?) ??
                                0) >
                            0)
                      Text(
                        context.l10n.dailyBonusCount(
                          ((data['daily_requests'] as Map)['bonus'] as num)
                              .toInt(),
                        ),
                        key: const ValueKey('daily-bonus'),
                      ),
                  ],
                  if (widget.showPayments &&
                      (widget.wallet == null || widget.redeem == null)) ...[
                    Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.credit_card_outlined),
                      title: Text(context.l10n.plansPayments),
                      subtitle: Text(context.l10n.paymentsPlanned),
                      trailing: Icon(
                        Icons.lock_outline,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
