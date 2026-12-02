import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

class UsageSheet extends StatefulWidget {
  const UsageSheet({super.key, this.usage, this.reload});
  final Future<Map<String, dynamic>>? usage;
  final Future<Map<String, dynamic>> Function()? reload;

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
                  SizedBox(height: 24),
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
                          : context.l10n.weeklyReplyCount(
                              data['completed_replies'] as Object,
                            ),
                      child: SizedBox(
                        width: 112,
                        height: 112,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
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
                            Text(
                              data == null
                                  ? '—'
                                  : '${data['completed_replies']}',
                              style: TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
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
              ),
            ),
          ),
        );
      },
    );
  }
}
