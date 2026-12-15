import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'ai_spend_card.dart';
import 'console_api.dart';
import 'widgets.dart';

/// Where an overview card leads.
enum ConsoleDestination {
  users,
  conversations,
  billing,
  teaching,
  activity,
  models,
}

class OverviewPage extends StatefulWidget {
  const OverviewPage({
    super.key,
    required this.api,
    required this.onNavigate,
    required this.onOpenUser,
    this.onLoaded,
  });
  final ConsoleApi api;
  final ValueChanged<ConsoleDestination> onNavigate;
  final ValueChanged<int> onOpenUser;
  final ValueChanged<Json>? onLoaded;

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  late Future<Json> _data = _load();

  Future<Json> _load() async {
    final data = await widget.api.overview();
    widget.onLoaded?.call(data);
    return data;
  }

  Future<void> _refresh() async {
    setState(() {
      _data = _load();
    });
    await _data.catchError((_) => <String, dynamic>{});
  }

  @override
  Widget build(BuildContext context) {
    final tx = context.tx;
    return ConsolePage(
      title: context.l10n.dashboardWelcome,
      intro: tx.overviewIntro,
      onRefresh: _refresh,
      actions: [
        OutlinedButton.icon(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
          label: Text(tx.refresh),
        ),
      ],
      children: [
        Loader<Json>(
          future: _data,
          onRetry: _refresh,
          builder: (context, data) => _body(context, data),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, Json data) {
    final tx = context.tx;
    final users = data['users'] as Json;
    final chats = data['conversations'] as Json;
    final billing = data['billing'] as Json;
    final teaching = data['teaching'] as Json;
    final ai = data['ai'] as Json;
    final pending = asInt(teaching['pending_escalations']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (billing['plans_enforced'] != true) ...[
          Card(
            margin: const EdgeInsets.only(bottom: 16),
            color: ChatFlexColors.orange.withValues(alpha: .08),
            child: ListTile(
              leading: const Icon(
                Icons.info_outline,
                color: ChatFlexColors.orangeStrong,
              ),
              title: Text(
                tx.plansNotEnforced,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ),
        ],
        ResponsiveGrid(
          children: [
            StatCard(
              icon: Icons.people_outline,
              label: tx.usersMetric,
              value: formatNumber(asInt(users['total'])),
              note: tx.newThisWeek(asInt(users['new_7d'])),
              onTap: () => widget.onNavigate(ConsoleDestination.users),
            ),
            StatCard(
              icon: Icons.chat_bubble_outline,
              label: tx.messagesToday,
              value: formatNumber(asInt(chats['messages_today'])),
              note: tx.conversationsTotal(asInt(chats['total'])),
              onTap: () => widget.onNavigate(ConsoleDestination.conversations),
            ),
            StatCard(
              icon: Icons.workspace_premium_outlined,
              label: tx.activeSubscriptions,
              value: formatNumber(asInt(billing['active_subscriptions'])),
              note: tx.revenue30(
                formatDinar(context, asInt(billing['revenue_30d_minor'])),
              ),
              onTap: () => widget.onNavigate(ConsoleDestination.billing),
            ),
            StatCard(
              icon: Icons.school_outlined,
              label: tx.pendingQuestions,
              value: formatNumber(pending),
              note: tx.activeLessons(asInt(teaching['active_lessons'])),
              highlight: pending > 0,
              onTap: () => widget.onNavigate(ConsoleDestination.teaching),
            ),
            StatCard(
              icon: Icons.lightbulb_outline,
              label: tx.tabUnmet,
              value: formatNumber(asInt(teaching['unmet_open'])),
              highlight: asInt(teaching['unmet_open']) > 0,
              onTap: () => widget.onNavigate(ConsoleDestination.activity),
            ),
            StatCard(
              icon: Icons.bolt_outlined,
              label: tx.aiToday,
              value: formatNumber(asInt(chats['requests_today'])),
              note:
                  '${tx.failedToday(asInt(chats['failed_today']))} · ${tx.providerLine(tx.providerName(ai['provider'] as String?), asInt(ai['platform_attempts_today']), asInt(ai['platform_daily_limit']))}',
              onTap: () => widget.onNavigate(ConsoleDestination.activity),
            ),
            StatCard(
              icon: Icons.credit_card_outlined,
              label: tx.unusedCards,
              value: formatNumber(asInt(billing['cards_unused'])),
              note: tx.redeemedCards(asInt(billing['cards_redeemed'])),
              onTap: () => widget.onNavigate(ConsoleDestination.billing),
            ),
          ],
        ),
        const SizedBox(height: 16),
        AiSpendCard(api: widget.api),
        SectionCard(
          title: tx.last14Days,
          trailing: Wrap(
            spacing: 12,
            children: [
              _Legend(color: ChatFlexColors.orange, label: tx.messagesSeries),
              _Legend(
                color: ChatFlexColors.cocoa.withValues(alpha: .55),
                label: tx.signupsSeries,
              ),
            ],
          ),
          child: _DailyChart(
            days: (data['daily'] as List)
                .cast<Map>()
                .map((e) => e.cast<String, dynamic>())
                .toList(),
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            final recentUsers = _recentUsers(
              context,
              (data['recent_users'] as List).cast<Map>(),
            );
            final recentActivity = _recentActivity(
              context,
              (data['recent_activity'] as List).cast<Map>(),
            );
            if (box.maxWidth < 760)
              return Column(children: [recentUsers, recentActivity]);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: recentUsers),
                const SizedBox(width: 16),
                Expanded(child: recentActivity),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _recentUsers(BuildContext context, List<Map> rows) => SectionCard(
    title: context.tx.recentUsers,
    trailing: TextButton(
      onPressed: () => widget.onNavigate(ConsoleDestination.users),
      child: Text(context.tx.viewAll),
    ),
    child: rows.isEmpty
        ? EmptyState(icon: Icons.person_outline, text: context.tx.noUsersYet)
        : Column(
            children: [
              for (final row in rows)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: InitialAvatar('${row['name']}'),
                  title: Text(
                    '${row['name']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${row['email']}',
                    textDirection: TextDirection.ltr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(
                    formatDate(row['created_at'] as String?),
                    style: const TextStyle(fontSize: 12),
                  ),
                  onTap: () => widget.onOpenUser(asInt(row['id'])),
                ),
            ],
          ),
  );

  Widget _recentActivity(BuildContext context, List<Map> rows) => SectionCard(
    title: context.tx.recentActivity,
    trailing: TextButton(
      onPressed: () => widget.onNavigate(ConsoleDestination.activity),
      child: Text(context.tx.viewAll),
    ),
    child: rows.isEmpty
        ? EmptyState(icon: Icons.history, text: context.tx.noActivity)
        : Column(
            children: [
              for (final row in rows)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: const Icon(Icons.history, size: 20),
                  title: Text(context.tx.eventLabel('${row['event']}')),
                  subtitle: Text(
                    '${row['actor'] ?? context.tx.system} · ${formatDateTime(row['created_at'] as String?)}',
                  ),
                ),
            ],
          ),
  );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 12)),
    ],
  );
}

/// Paired daily bars for customer messages and sign-ups.
class _DailyChart extends StatelessWidget {
  const _DailyChart({required this.days});
  final List<Json> days;

  @override
  Widget build(BuildContext context) {
    final peak = days.fold<int>(1, (max, day) {
      final m = asInt(day['messages']);
      final s = asInt(day['signups']);
      return [max, m, s].reduce((a, b) => a > b ? a : b);
    });
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return SizedBox(
      height: 170,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final day in days)
              Expanded(
                child: Tooltip(
                  message:
                      '${day['day']}\n${context.tx.messagesSeries}: ${day['messages']}\n${context.tx.signupsSeries}: ${day['signups']}',
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _bar(
                              asInt(day['messages']) / peak,
                              ChatFlexColors.orange,
                            ),
                            const SizedBox(width: 2),
                            _bar(
                              asInt(day['signups']) / peak,
                              ChatFlexColors.cocoa.withValues(alpha: .55),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${day['day']}'.substring(8),
                        style: TextStyle(fontSize: 10, color: muted),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bar(double ratio, Color color) => Flexible(
    child: FractionallySizedBox(
      heightFactor: ratio <= 0 ? .015 : ratio,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 12),
        decoration: BoxDecoration(
          color: color,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
        ),
      ),
    ),
  );
}
