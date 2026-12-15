import 'package:flutter/material.dart';

import 'console_api.dart';
import 'conversations_page.dart';
import 'widgets.dart';

/// «طلبات ما تنفذتش»: what customers asked for that the assistant could not
/// do, grouped by kind. The owner writes the best way to handle each kind;
/// the assistant keeps it for every chat and goes back to the customers who
/// were waiting with a new answer.
class UnmetRequestsTab extends StatefulWidget {
  const UnmetRequestsTab({super.key, required this.api});
  final ConsoleApi api;

  @override
  State<UnmetRequestsTab> createState() => _UnmetRequestsTabState();
}

class _UnmetRequestsTabState extends State<UnmetRequestsTab>
    with AutomaticKeepAliveClientMixin {
  String _status = 'open';
  int _page = 1;
  late Future<PageResult> _data = _load();

  @override
  bool get wantKeepAlive => true;

  Future<PageResult> _load() =>
      widget.api.unmetRequests(status: _status, page: _page);

  void _reload({int page = 1}) => setState(() {
    _page = page;
    _data = _load();
  });

  Future<void> _teach(Map group) async {
    final tx = context.tx;
    final how = await askText(
      context,
      title: '${tx.unmetTeach}: ${group['category']}',
      label: tx.unmetHow,
      body: tx.unmetTeachHint,
      maxLength: 1800,
      validator: (value) => value.trim().length < 3 ? tx.unmetHow : null,
    );
    if (how == null || how.trim().isEmpty || !mounted) return;
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tx.unmetAnswerTitle),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(tx.unmetAnswerBody(asInt(group['customers']))),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tx.unmetAnswerNo),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tx.unmetAnswerYes),
          ),
        ],
      ),
    );
    if (answer == null || !mounted) return;
    try {
      final result = await widget.api.solveUnmet(
        '${group['key']}',
        how.trim(),
        answer,
      );
      if (!mounted) return;
      showNotice(
        context,
        tx.unmetSolvedNotice(
          asInt(result['solved']),
          asInt(result['retrying']),
        ),
      );
      _reload(page: _page);
    } catch (error) {
      if (mounted) {
        showNotice(context, failureText(context, error), error: true);
      }
    }
  }

  Future<void> _dismiss(Map group, {bool reopen = false}) async {
    final key = '${group['key']}';
    final ok = await runAction(
      context,
      () => reopen ? widget.api.reopenUnmet(key) : widget.api.dismissUnmet(key),
    );
    if (ok && mounted) _reload(page: _page);
  }

  String? _retryLabel(String? status) {
    final tx = context.tx;
    return switch (status) {
      'sent' => tx.unmetRetrySent,
      'still' => tx.unmetRetryStill,
      'queued' => tx.unmetRetryQueued,
      'failed' => tx.unmetRetryFailed,
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tx = context.tx;
    return ConsolePage(
      title: tx.tabUnmet,
      onRefresh: () async => _reload(page: _page),
      actions: [
        OutlinedButton.icon(
          onPressed: () => _reload(page: _page),
          icon: const Icon(Icons.refresh),
          label: Text(tx.refresh),
        ),
      ],
      children: [
        FilterBar(
          options: [
            ('open', tx.unmetOpen),
            ('solved', tx.unmetSolved),
            ('dismissed', tx.unmetDismissed),
          ],
          selected: _status,
          onSelected: (value) {
            _status = value;
            _reload();
          },
        ),
        const SizedBox(height: 16),
        Loader<PageResult>(
          future: _data,
          onRetry: () => _reload(page: _page),
          builder: (context, result) {
            final summary = (result.extra['summary'] as Map?) ?? const {};
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ResponsiveGrid(
                  children: [
                    StatCard(
                      icon: Icons.lightbulb_outline,
                      label: tx.unmetOpen,
                      value: formatNumber(asInt(summary['open'])),
                      note: '${tx.unmetKinds}: ${asInt(summary['kinds'])}',
                      highlight: asInt(summary['open']) > 0,
                    ),
                    StatCard(
                      icon: Icons.today_outlined,
                      label: tx.unmetToday,
                      value: formatNumber(asInt(summary['today'])),
                    ),
                    StatCard(
                      icon: Icons.reply_all_outlined,
                      label: tx.unmetAnsweredAgain,
                      value: formatNumber(asInt(summary['answered_again'])),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(
                    children: [
                      if (result.items.isEmpty)
                        EmptyState(
                          icon: Icons.check_circle_outline,
                          text: tx.noUnmet,
                        ),
                      for (final (index, group) in result.items.indexed) ...[
                        if (index > 0) const Divider(height: 1),
                        _group(context, group),
                      ],
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Pager(
                          page: result.page,
                          lastPage: result.lastPage,
                          total: result.total,
                          onPage: (page) => _reload(page: page),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _group(BuildContext context, Map group) {
    final tx = context.tx;
    final examples = (group['examples'] as List?) ?? const [];
    return ExpansionTile(
      leading: const Icon(Icons.lightbulb_outline),
      title: Text(
        '${group['category']}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        '${tx.unmetCount(asInt(group['count']), asInt(group['customers']))}'
        ' · ${formatDateTime(group['last_at'] as String?)}',
      ),
      trailing: Pill('×${asInt(group['count'])}'),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final example in examples.cast<Map>()) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: const Icon(Icons.person_outline, size: 20),
            title: SelectableText('«${example['request']}»'),
            subtitle: Text(
              [
                if ('${example['need'] ?? ''}'.isNotEmpty)
                  '${tx.unmetNeed}: ${example['need']}',
                formatDateTime(example['created_at'] as String?),
                ?_retryLabel(example['retry_status'] as String?),
              ].join(' · '),
              style: const TextStyle(fontSize: 12),
            ),
            trailing: example['conversation_id'] == null
                ? null
                : IconButton(
                    tooltip: tx.navConversations,
                    icon: const Icon(Icons.forum_outlined),
                    onPressed: () => openConversation(
                      context,
                      widget.api,
                      asInt(example['conversation_id']),
                    ),
                  ),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (_status == 'open') ...[
              FilledButton.icon(
                onPressed: () => _teach(group),
                icon: const Icon(Icons.school_outlined),
                label: Text(tx.unmetTeach),
              ),
              TextButton(
                onPressed: () => _dismiss(group),
                child: Text(tx.unmetDismiss),
              ),
            ],
            if (_status == 'dismissed')
              TextButton(
                onPressed: () => _dismiss(group, reopen: true),
                child: Text(tx.unmetReopen),
              ),
          ],
        ),
      ],
    );
  }
}
