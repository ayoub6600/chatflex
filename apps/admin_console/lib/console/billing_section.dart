import 'package:flutter/material.dart';

import '../session/billing_panel.dart';
import 'console_api.dart';
import 'console_text.dart';
import 'users_page.dart';
import 'widgets.dart';

/// Plans and card generation (existing panel), subscriptions sold, and the card inventory.
class BillingSection extends StatelessWidget {
  const BillingSection({super.key, required this.api});
  final ConsoleApi api;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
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
            Tab(
              icon: const Icon(Icons.swap_horiz_rounded),
              text: context.tx.tabLypay,
            ),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              BillingPanel(api: api.admin),
              _SalesTab(api: api),
              _CardsTab(api: api),
              _LypayTab(api: api),
            ],
          ),
        ),
      ],
    ),
  );
}

String _sourceLabel(ConsoleText tx, Object? source) => switch (source) {
  'card' => tx.sourceCard,
  'moamalat' => tx.sourceMoamalat,
  'lypay' => tx.sourceLypay,
  _ => tx.sourceManual,
};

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
                ('moamalat', tx.sourceMoamalat),
                ('lypay', tx.sourceLypay),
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
                              '${(row['user'] as Map)['email']} · ${_sourceLabel(tx, row['source'])}'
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

class _LypayTab extends StatefulWidget {
  const _LypayTab({required this.api});
  final ConsoleApi api;

  @override
  State<_LypayTab> createState() => _LypayTabState();
}

class _LypayTabState extends State<_LypayTab>
    with AutomaticKeepAliveClientMixin {
  String _status = 'sent';
  int _page = 1;
  late Future<PageResult> _data = _load();

  @override
  bool get wantKeepAlive => true;

  Future<PageResult> _load() =>
      widget.api.lypayRequests(status: _status, page: _page);

  void _reload({int page = 1}) => setState(() {
    _page = page;
    _data = _load();
  });

  Future<void> _receipt(Json row) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('${context.tx.lypayReceipt} · ${row['reference']}'),
      content: SizedBox(
        width: 420,
        child: FutureBuilder(
          future: widget.api.lypayReceipt(asInt(row['id'])),
          builder: (context, snapshot) {
            if (snapshot.hasError) return Text(context.tx.loadError);
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return InteractiveViewer(
              child: Image.memory(
                snapshot.data!,
                errorBuilder: (_, _, _) => Text(context.tx.loadError),
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tx.close),
        ),
      ],
    ),
  );

  Future<void> _approve(Json row) async {
    final tx = context.tx;
    final ok = await confirmAction(
      context,
      title:
          '${tx.lypayApprove} · ${formatDinar(context, asInt(row['amount_minor']))}',
      body: tx.lypayApproveBody,
      action: tx.lypayApprove,
    );
    if (!ok || !mounted) return;
    if (await runAction(
      context,
      () => widget.api.approveLypay(asInt(row['id'])),
    )) {
      _reload(page: _page);
    }
  }

  Future<void> _reject(Json row) async {
    final tx = context.tx;
    final reason = await askText(
      context,
      title: '${tx.lypayReject} · ${row['reference']}',
      label: tx.lypayRejectReason,
      maxLength: 200,
      validator: (value) =>
          value.trim().length < 3 ? tx.lypayRejectReason : null,
      action: tx.lypayReject,
      destructive: true,
    );
    if (reason == null || !mounted) return;
    if (await runAction(
      context,
      () => widget.api.rejectLypay(asInt(row['id']), reason.trim()),
    )) {
      _reload(page: _page);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tx = context.tx;
    return ConsolePage(
      title: tx.tabLypay,
      onRefresh: () async => _reload(page: _page),
      actions: [
        OutlinedButton.icon(
          onPressed: () => _reload(page: _page),
          icon: const Icon(Icons.refresh),
          label: Text(tx.refresh),
        ),
      ],
      children: [
        _LypaySettingsCard(api: widget.api),
        const SizedBox(height: 16),
        FilterBar(
          options: [
            ('sent', tx.lypayPending),
            ('approved', tx.lypayApproved),
            ('rejected', tx.lypayRejected),
            ('all', tx.all),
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
          builder: (context, result) => Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Column(
                children: [
                  if (result.items.isEmpty)
                    EmptyState(
                      icon: Icons.swap_horiz_rounded,
                      text: tx.lypayNone,
                    ),
                  for (final (index, row) in result.items.indexed) ...[
                    if (index > 0) const Divider(height: 1),
                    ListTile(
                      key: ValueKey('lypay-${row['id']}'),
                      leading: IconButton(
                        tooltip: tx.lypayReceipt,
                        onPressed: () => _receipt(row),
                        icon: const Icon(Icons.receipt_long_outlined),
                      ),
                      title: Text(
                        '${row['reference']} · ${formatDinar(context, asInt(row['amount_minor']))}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${(row['user'] as Map)['email']} · ${tx.ar ? row['plan_name_ar'] : row['plan_name_en']}\n'
                        '${formatDateTime(row['created_at'] as String?)}'
                        '${row['duplicate_of'] == null ? '' : ' · ${tx.lypayDuplicate}'}'
                        '${row['reject_reason'] == null ? '' : '\n${row['reject_reason']}'}',
                      ),
                      isThreeLine: true,
                      trailing: row['status'] == 'sent'
                          ? Wrap(
                              spacing: 4,
                              children: [
                                IconButton(
                                  tooltip: tx.lypayReject,
                                  onPressed: () => _reject(row),
                                  icon: Icon(
                                    Icons.close_rounded,
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                                FilledButton(
                                  key: ValueKey('lypay-approve-${row['id']}'),
                                  onPressed: () => _approve(row),
                                  child: Text(tx.lypayApproveShort),
                                ),
                              ],
                            )
                          : row['status'] == 'approved'
                          ? Pill(tx.lypayApproved, tone: PillTone.good)
                          : Pill(tx.lypayRejected, tone: PillTone.bad),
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
}

/// The company account customers transfer to, and the switch that offers LYPay.
class _LypaySettingsCard extends StatefulWidget {
  const _LypaySettingsCard({required this.api});
  final ConsoleApi api;

  @override
  State<_LypaySettingsCard> createState() => _LypaySettingsCardState();
}

class _LypaySettingsCardState extends State<_LypaySettingsCard> {
  final _fields = {
    for (final key in [
      'bank_name',
      'account_name',
      'account_number',
      'iban',
      'note',
    ])
      key: TextEditingController(),
  };
  bool _enabled = false;
  bool _loaded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    widget.api.lypaySettings().then(_fill).catchError((_) {});
  }

  void _fill(Json settings) {
    if (!mounted) return;
    setState(() {
      _enabled = settings['enabled'] == true;
      for (final entry in _fields.entries) {
        entry.value.text = '${settings[entry.key] ?? ''}';
      }
      _loaded = true;
    });
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await runAction(context, () async {
      _fill(
        await widget.api.saveLypaySettings({
          'enabled': _enabled,
          for (final entry in _fields.entries)
            entry.key: entry.value.text.trim().isEmpty
                ? null
                : entry.value.text.trim(),
        }),
      );
    });
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final tx = context.tx;
    final labels = {
      'bank_name': tx.lypayBank,
      'account_name': tx.lypayAccountName,
      'account_number': tx.lypayAccountNumber,
      'iban': tx.lypayIban,
      'note': tx.lypayNote,
    };
    return SectionCard(
      title: tx.lypaySettings,
      child: !_loaded
          ? const LinearProgressIndicator()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  key: const ValueKey('lypay-enabled'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(tx.lypayEnabled),
                  value: _enabled,
                  onChanged: (value) => setState(() => _enabled = value),
                ),
                for (final entry in _fields.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: entry.value,
                      decoration: InputDecoration(labelText: labels[entry.key]),
                    ),
                  ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(tx.save),
                  ),
                ),
              ],
            ),
    );
  }
}
