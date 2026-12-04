import 'dart:convert';

import 'package:flutter/material.dart';

import 'console_api.dart';
import 'conversations_page.dart';
import 'widgets.dart';

class ActivityPage extends StatelessWidget {
  const ActivityPage({super.key, required this.api});
  final ConsoleApi api;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Column(
      children: [
        TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(
              icon: const Icon(Icons.bolt_outlined),
              text: context.tx.tabRequests,
            ),
            Tab(
              icon: const Icon(Icons.shield_outlined),
              text: context.tx.tabAudit,
            ),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              _RequestsTab(api: api),
              _AuditTab(api: api),
            ],
          ),
        ),
      ],
    ),
  );
}

class _RequestsTab extends StatefulWidget {
  const _RequestsTab({required this.api});
  final ConsoleApi api;

  @override
  State<_RequestsTab> createState() => _RequestsTabState();
}

class _RequestsTabState extends State<_RequestsTab>
    with AutomaticKeepAliveClientMixin {
  String _status = 'all';
  int _page = 1;
  late Future<PageResult> _data = _load();

  @override
  bool get wantKeepAlive => true;

  Future<PageResult> _load() =>
      widget.api.requests(status: _status, page: _page);

  void _reload({int page = 1}) => setState(() {
    _page = page;
    _data = _load();
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tx = context.tx;
    return ConsolePage(
      title: tx.tabRequests,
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
            ('all', tx.all),
            ('completed', tx.statusCompleted),
            ('failed', tx.statusFailed),
            ('pending', tx.statusPending),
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
            final summary = ((result.extra['summary'] as List?) ?? const [])
                .cast<Map>();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (summary.isNotEmpty) ...[
                  Text(
                    tx.last30Days,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  ResponsiveGrid(
                    children: [
                      for (final row in summary)
                        StatCard(
                          icon: Icons.memory_outlined,
                          label: tx.providerName(row['provider'] as String?),
                          value: formatNumber(asInt(row['requests'])),
                          note: tx.tokens(
                            asInt(row['input_tokens']),
                            asInt(row['output_tokens']),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        if (result.items.isEmpty)
                          EmptyState(
                            icon: Icons.bolt_outlined,
                            text: tx.noRequests,
                          ),
                        for (final (index, row) in result.items.indexed) ...[
                          if (index > 0) const Divider(height: 1),
                          ListTile(
                            leading: _statusIcon(row['status'] as String?),
                            title: Text('${(row['user'] as Map)['email']}'),
                            subtitle: Text(
                              '${tx.providerName(row['provider'] as String?)}${row['model'] == null ? '' : ' · ${row['model']}'}'
                              '${row['input_tokens'] == null ? '' : ' · ${tx.tokens(asInt(row['input_tokens']), asInt(row['output_tokens']))}'}',
                            ),
                            trailing: Text(
                              formatDateTime(row['created_at'] as String?),
                              style: const TextStyle(fontSize: 12),
                            ),
                            onTap: () => openConversation(
                              context,
                              widget.api,
                              asInt(row['conversation_id']),
                            ),
                          ),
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
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _statusIcon(String? status) => switch (status) {
    'completed' => const Icon(Icons.check_circle, color: Color(0xFF1E8E5A)),
    'failed' => Icon(Icons.error, color: Theme.of(context).colorScheme.error),
    _ => const Icon(Icons.hourglass_top, color: Color(0xFFB7791F)),
  };
}

class _AuditTab extends StatefulWidget {
  const _AuditTab({required this.api});
  final ConsoleApi api;

  @override
  State<_AuditTab> createState() => _AuditTabState();
}

class _AuditTabState extends State<_AuditTab>
    with AutomaticKeepAliveClientMixin {
  String _group = '';
  int _page = 1;
  late Future<PageResult> _data = _load();

  @override
  bool get wantKeepAlive => true;

  Future<PageResult> _load() => widget.api.auditLog(event: _group, page: _page);

  void _reload({int page = 1}) => setState(() {
    _page = page;
    _data = _load();
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tx = context.tx;
    return ConsolePage(
      title: tx.tabAudit,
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
            ('', tx.all),
            ('session', tx.groupSessions),
            ('billing', tx.groupBilling),
            ('user', tx.groupUsers),
            ('ai', tx.groupAi),
            ('teaching', tx.groupTeaching),
            ('conversation', tx.navConversations),
          ],
          selected: _group,
          onSelected: (value) {
            _group = value;
            _reload();
          },
        ),
        const SizedBox(height: 16),
        Loader<PageResult>(
          future: _data,
          onRetry: () => _reload(page: _page),
          builder: (context, result) => Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Column(
                children: [
                  if (result.items.isEmpty)
                    EmptyState(icon: Icons.shield_outlined, text: tx.noAudit),
                  for (final (index, row) in result.items.indexed) ...[
                    if (index > 0) const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.history),
                      title: Text(tx.eventLabel('${row['event']}')),
                      subtitle: Text(
                        '${(row['actor'] as Map?)?['name'] ?? tx.system} · ${formatDateTime(row['created_at'] as String?)}'
                        '${row['details'] == null ? '' : '\n${_details(row['details'])}'}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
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
          ),
        ),
      ],
    );
  }

  String _details(Object? details) {
    if (details is Map) {
      return details.entries
          .map(
            (e) =>
                '${e.key}: ${e.value is String ? e.value : jsonEncode(e.value)}',
          )
          .join(' · ');
    }
    return '$details';
  }
}
