import 'package:flutter/material.dart';

import '../session/billing_panel.dart';
import 'console_api.dart';
import 'users_page.dart';
import 'widgets.dart';

/// Plans and card generation (existing panel), subscriptions sold, and the card inventory.
class BillingSection extends StatelessWidget {
  const BillingSection({super.key, required this.api});
  final ConsoleApi api;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Column(
      children: [
        TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(
              icon: const Icon(Icons.workspace_premium_outlined),
              text: context.tx.tabPlans,
            ),
            Tab(
              icon: const Icon(Icons.payments_outlined),
              text: context.tx.tabSales,
            ),
            Tab(
              icon: const Icon(Icons.credit_card_outlined),
              text: context.tx.tabCards,
            ),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              BillingPanel(api: api.admin),
              _SalesTab(api: api),
              _CardsTab(api: api),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SalesTab extends StatefulWidget {
  const _SalesTab({required this.api});
  final ConsoleApi api;

  @override
  State<_SalesTab> createState() => _SalesTabState();
}

class _SalesTabState extends State<_SalesTab>
    with AutomaticKeepAliveClientMixin {
  String _source = 'all';
  String _state = 'all';
  int _page = 1;
  late Future<PageResult> _data = _load();

  @override
  bool get wantKeepAlive => true;

  Future<PageResult> _load() =>
      widget.api.subscriptions(source: _source, state: _state, page: _page);

  void _reload({int page = 1}) => setState(() {
    _page = page;
    _data = _load();
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tx = context.tx;
    return ConsolePage(
      title: tx.tabSales,
      onRefresh: () async => _reload(page: _page),
      actions: [
        OutlinedButton.icon(
          onPressed: () => _reload(page: _page),
          icon: const Icon(Icons.refresh),
          label: Text(tx.refresh),
        ),
      ],
      children: [
        Wrap(
          spacing: 20,
          runSpacing: 10,
          children: [
            FilterBar(
              options: [
                ('all', tx.all),
                ('card', tx.sourceCard),
                ('manual', tx.sourceManual),
              ],
              selected: _source,
              onSelected: (value) {
                _source = value;
                _reload();
              },
            ),
            FilterBar(
              options: [
                ('all', tx.all),
                ('active', tx.filterActive),
                ('ended', tx.filterEnded),
              ],
              selected: _state,
              onSelected: (value) {
                _state = value;
                _reload();
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        Loader<PageResult>(
          future: _data,
          onRetry: () => _reload(page: _page),
          builder: (context, result) {
            final totals = (result.extra['totals'] as Map?) ?? const {};
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ResponsiveGrid(
                  children: [
                    StatCard(
                      icon: Icons.calendar_month_outlined,
                      label: tx.salesMonth,
                      value: formatDinar(context, asInt(totals['month_minor'])),
                      note: tx.salesCount(asInt(totals['month_count'])),
                    ),
                    StatCard(
                      icon: Icons.account_balance_wallet_outlined,
                      label: tx.salesAll,
                      value: formatDinar(context, asInt(totals['all_minor'])),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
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
                            icon: Icons.payments_outlined,
                            text: tx.noSales,
                          ),
                        for (final (index, row) in result.items.indexed) ...[
                          if (index > 0) const Divider(height: 1),
                          ListTile(
                            leading: Icon(
                              row['source'] == 'card'
                                  ? Icons.credit_card
                                  : Icons.payments_outlined,
                            ),
                            title: Text(
                              '${tx.ar ? row['plan_name_ar'] : row['plan_name_en']} · ${formatDinar(context, asInt(row['price_minor']))}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              '${(row['user'] as Map)['email']} · ${row['source'] == 'card' ? tx.sourceCard : tx.sourceManual}'
                              '${row['source_ref'] == null ? '' : ' (${row['source_ref']})'}\n'
                              '${formatDateTime(row['created_at'] as String?)} · ${tx.unitsOf(asInt(row['units_remaining']), asInt(row['units_granted']))}',
                            ),
                            isThreeLine: true,
                            trailing: row['active'] == true
                                ? Pill(tx.filterActive, tone: PillTone.good)
                                : Pill(tx.ended),
                            onTap: () => openUser(
                              context,
                              widget.api,
                              asInt((row['user'] as Map)['id']),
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
}

class _CardsTab extends StatefulWidget {
  const _CardsTab({required this.api});
  final ConsoleApi api;

  @override
  State<_CardsTab> createState() => _CardsTabState();
}

class _CardsTabState extends State<_CardsTab>
    with AutomaticKeepAliveClientMixin {
  String _batch = '';
  String _status = 'all';
  int _page = 1;
  late Future<PageResult> _data = _load();

  @override
  bool get wantKeepAlive => true;

  Future<PageResult> _load() =>
      widget.api.cards(batch: _batch, status: _status, page: _page);

  void _reload({int page = 1}) => setState(() {
    _page = page;
    _data = _load();
  });

  Future<void> _voidCard(Json card) async {
    final tx = context.tx;
    final ok = await confirmAction(
      context,
      title: '${tx.voidCard} •••• ${card['last4']}',
      body: tx.voidCardBody,
      action: tx.voidCard,
      destructive: true,
    );
    if (!ok || !mounted) return;
    if (await runAction(context, () => widget.api.voidCard(asInt(card['id']))))
      _reload(page: _page);
  }

  Future<void> _voidBatch(String batch) async {
    final tx = context.tx;
    final ok = await confirmAction(
      context,
      title: tx.voidBatch,
      body: tx.voidBatchBody(batch),
      action: tx.voidBatch,
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      final count = await widget.api.voidBatch(batch);
      if (mounted) showNotice(context, tx.voidedCount(count));
    } catch (error) {
      if (mounted)
        showNotice(context, failureText(context, error), error: true);
    }
    if (mounted) _reload(page: _page);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tx = context.tx;
    return ConsolePage(
      title: tx.tabCards,
      onRefresh: () async => _reload(page: _page),
      actions: [
        if (_batch.isNotEmpty)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => _voidBatch(_batch),
            icon: const Icon(Icons.block),
            label: Text(tx.voidBatch),
          ),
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
            ('unused', tx.cardUnused),
            ('redeemed', tx.cardRedeemed),
            ('void', tx.cardVoid),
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
            final batches = ((result.extra['batches'] as List?) ?? const [])
                .cast<Map>();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (batches.isNotEmpty) ...[
                  Text(
                    tx.batches,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text(tx.all),
                        selected: _batch.isEmpty,
                        onSelected: (_) {
                          _batch = '';
                          _reload();
                        },
                      ),
                      for (final batch in batches)
                        ChoiceChip(
                          label: Text(
                            '${batch['batch']} · ${tx.batchLine(asInt(batch['unused']), asInt(batch['total']))}',
                          ),
                          selected: _batch == batch['batch'],
                          onSelected: (_) {
                            _batch = '${batch['batch']}';
                            _reload();
                          },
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
                            icon: Icons.credit_card_off_outlined,
                            text: tx.noCards,
                          ),
                        for (final (index, card) in result.items.indexed) ...[
                          if (index > 0) const Divider(height: 1),
                          ListTile(
                            leading: const Icon(Icons.credit_card),
                            title: Text(
                              '•••• ${card['last4']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1,
                              ),
                            ),
                            subtitle: Text(
                              '${card['batch']} · ${tx.ar ? card['plan_name_ar'] : card['plan_name_en']}'
                              '${card['redeemed_by'] == null ? '' : '\n${tx.redeemedBy('${card['redeemed_by']}')} · ${formatDateTime(card['redeemed_at'] as String?)}'}',
                            ),
                            trailing: card['status'] == 'unused'
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Pill(tx.cardUnused, tone: PillTone.good),
                                      IconButton(
                                        tooltip: tx.voidCard,
                                        onPressed: () => _voidCard(card),
                                        icon: Icon(
                                          Icons.block,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error,
                                        ),
                                      ),
                                    ],
                                  )
                                : card['status'] == 'redeemed'
                                ? Pill(tx.cardRedeemed, tone: PillTone.brand)
                                : Pill(tx.cardVoid, tone: PillTone.bad),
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
}
