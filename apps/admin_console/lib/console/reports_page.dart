import 'package:flutter/material.dart';

import 'console_api.dart';
import 'console_text.dart';
import 'widgets.dart';

/// «البلاغات»: what customers reported (a reply, or a student on the leaderboard)
/// and what the content filters refused. Reports are answered within 24 hours.
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.api});
  final ConsoleApi api;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  String _status = 'open';
  int _page = 1;
  late Future<PageResult> _reports = _load();
  late Future<PageResult> _events = widget.api.safetyEvents();

  Future<PageResult> _load() =>
      widget.api.safetyReports(status: _status, page: _page);

  Future<void> _reload() async {
    setState(() {
      _reports = _load();
      _events = widget.api.safetyEvents();
    });
    await _reports.catchError((_) => const PageResult(items: []));
  }

  String _t(String arabic, String english) => context.tx.ar ? arabic : english;

  String _reason(String? reason) => switch (reason) {
    'sexual' => _t('محتوى جنسي', 'Sexual content'),
    'violence' => _t('عنف', 'Violence'),
    'hate' => _t('كراهية', 'Hate'),
    'harassment' => _t('تنمر أو مضايقة', 'Harassment'),
    'self_harm' => _t('إيذاء النفس', 'Self-harm'),
    'illegal' => _t('غير قانوني', 'Illegal'),
    'spam' => _t('إزعاج', 'Spam'),
    _ => _t('سبب ثاني', 'Other'),
  };

  Future<void> _resolve(Json report, String action) async {
    final player = report['kind'] == 'player';
    final (title, body) = switch (action) {
      'remove' => (
        player ? _t('نرجّع الاسم «طالب»؟', 'Reset the nickname?') : _t('نشيل الرد؟', 'Remove the reply?'),
        player
            ? _t('اسم الطالب يرجع «طالب» وما يبانش للبقية.', 'The nickname becomes a plain placeholder.')
            : _t('الرد يتبدل بجملة «هذا الرد تشال بعد مراجعة بلاغ».', 'The reply is replaced for good.'),
      ),
      'suspend' => (
        _t('نوقف الحساب؟', 'Suspend the account?'),
        _t('الحساب المبلغ عليه يتوقف واسمه يرجع «طالب».', 'The reported account is suspended and its nickname reset.'),
      ),
      _ => (_t('نسكّر البلاغ بدون إجراء؟', 'Dismiss the report?'), _t('ما فيش شي غلط في المحتوى.', 'Nothing was wrong.')),
    };
    final ok = await confirmAction(
      context,
      title: title,
      body: body,
      action: _t('تأكيد', 'Confirm'),
      destructive: action != 'dismiss',
    );
    if (!ok || !mounted) return;
    if (await runAction(context, () => widget.api.resolveReport(report['id'] as int, action))) {
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) => ConsolePage(
    title: _t('البلاغات والمحتوى الممنوع', 'Reports and blocked content'),
    intro: _t(
      'بلاغات الزبائن على الردود وعلى الطلاب. لازم كل بلاغ يتراجع خلال 24 ساعة.',
      'Customer reports on replies and students. Every report must be reviewed within 24 hours.',
    ),
    onRefresh: _reload,
    actions: [
      OutlinedButton.icon(
        onPressed: _reload,
        icon: const Icon(Icons.refresh),
        label: Text(context.tx.refresh),
      ),
    ],
    children: [
      Loader<PageResult>(
        future: _reports,
        onRetry: _reload,
        builder: (context, page) {
          final summary = (page.extra['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ResponsiveGrid(
                children: [
                  StatCard(
                    icon: Icons.flag_outlined,
                    label: _t('بلاغات مفتوحة', 'Open reports'),
                    value: '${summary['open'] ?? 0}',
                    highlight: (summary['open'] ?? 0) != 0,
                  ),
                  StatCard(
                    icon: Icons.block_rounded,
                    label: _t('طلبات انرفضت (24 ساعة)', 'Refused (24 hours)'),
                    value: '${summary['refused_today'] ?? 0}',
                  ),
                  StatCard(
                    icon: Icons.person_off_outlined,
                    label: _t('حسابات توقفت تلقائيًا (أسبوع)', 'Auto-suspended (week)'),
                    value: '${summary['auto_suspended_week'] ?? 0}',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  for (final (value, label) in [
                    ('open', _t('مفتوحة', 'Open')),
                    ('removed', _t('انشالت', 'Removed')),
                    ('suspended', _t('توقف الحساب', 'Suspended')),
                    ('dismissed', _t('مسكّرة', 'Dismissed')),
                  ])
                    ChoiceChip(
                      key: Key('reports-$value'),
                      label: Text(label),
                      selected: _status == value,
                      onSelected: (_) {
                        _status = value;
                        _page = 1;
                        _reload();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (page.items.isEmpty)
                EmptyState(icon: Icons.verified_user_outlined, text: _t('ما فيش بلاغات هنا.', 'No reports here.'))
              else
                for (final report in page.items) _ReportCard(
                  report: report,
                  reason: _reason(report['reason'] as String?),
                  t: _t,
                  onResolve: report['status'] == 'open' ? (action) => _resolve(report, action) : null,
                ),
              if (page.lastPage > 1)
                Pager(
                  page: page.page,
                  lastPage: page.lastPage,
                  total: page.total,
                  onPage: (value) {
                    _page = value;
                    _reload();
                  },
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 20),
      SectionCard(
        title: _t('آخر الطلبات اللي انرفضت', 'Latest refused requests'),
        child: Loader<PageResult>(
          future: _events,
          onRetry: _reload,
          builder: (context, page) => page.items.isEmpty
              ? EmptyState(icon: Icons.shield_outlined, text: _t('ما فيش شي انرفض.', 'Nothing refused yet.'))
              : Column(
                  children: [
                    for (final event in page.items.take(20))
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.block_rounded, size: 18),
                        title: Text('${event['category']} · ${event['where']}'),
                        subtitle: Text('${event['excerpt'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing: Text(
                          event['user_id'] == null ? _t('زائر', 'Guest') : '#${event['user_id']}',
                        ),
                      ),
                  ],
                ),
        ),
      ),
    ],
  );
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report, required this.reason, required this.t, this.onResolve});
  final Json report;
  final String reason;
  final String Function(String arabic, String english) t;
  final void Function(String action)? onResolve;

  @override
  Widget build(BuildContext context) {
    final player = report['kind'] == 'player';
    final note = (report['note'] as String?) ?? '';
    return Card(
      key: Key('report-${report['id']}'),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Pill(player ? t('طالب', 'Student') : t('رد', 'Reply'), tone: PillTone.brand),
                Pill(reason, tone: PillTone.warn),
                Text('${report['created_at'] ?? ''}', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText('${report['snapshot'] ?? ''}'),
            if (note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('${t('ملاحظة المبلّغ', 'Reporter note')}: $note', style: Theme.of(context).textTheme.bodySmall),
            ],
            if (onResolve != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    key: Key('report-remove-${report['id']}'),
                    onPressed: () => onResolve!('remove'),
                    child: Text(player ? t('رجّع الاسم «طالب»', 'Reset nickname') : t('شيل الرد', 'Remove reply')),
                  ),
                  if (player)
                    FilledButton.tonal(
                      key: Key('report-suspend-${report['id']}'),
                      onPressed: () => onResolve!('suspend'),
                      child: Text(t('وقّف الحساب', 'Suspend account')),
                    ),
                  TextButton(
                    key: Key('report-dismiss-${report['id']}'),
                    onPressed: () => onResolve!('dismiss'),
                    child: Text(t('ما فيه شي', 'Dismiss')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
