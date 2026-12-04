import 'package:flutter/material.dart';

import '../session/admin_api.dart';
import 'console_api.dart';
import 'conversations_page.dart';
import 'widgets.dart';

Future<void> openUser(BuildContext context, ConsoleApi api, int id) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserDetailPage(api: api, userId: id),
      ),
    );

class UsersPage extends StatefulWidget {
  const UsersPage({super.key, required this.api});
  final ConsoleApi api;

  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  String _search = '';
  String _filter = 'all';
  int _page = 1;
  late Future<PageResult> _data = _load();

  Future<PageResult> _load() =>
      widget.api.users(search: _search, filter: _filter, page: _page);

  void _reload({int page = 1}) => setState(() {
    _page = page;
    _data = _load();
  });

  @override
  Widget build(BuildContext context) {
    final tx = context.tx;
    return ConsolePage(
      title: tx.usersTitle,
      intro: tx.usersIntro,
      onRefresh: () async => _reload(page: _page),
      actions: [
        OutlinedButton.icon(
          onPressed: () => _reload(page: _page),
          icon: const Icon(Icons.refresh),
          label: Text(tx.refresh),
        ),
      ],
      children: [
        SearchField(
          hint: tx.searchUsers,
          onSearch: (value) {
            _search = value;
            _reload();
          },
        ),
        const SizedBox(height: 12),
        FilterBar(
          options: [
            ('all', tx.all),
            ('subscribed', tx.filterSubscribed),
            ('unverified', tx.filterUnverified),
            ('suspended', tx.filterSuspended),
            ('admins', tx.filterAdmins),
          ],
          selected: _filter,
          onSelected: (value) {
            _filter = value;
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
                      icon: Icons.person_search_outlined,
                      text: tx.noUsers,
                    ),
                  for (final (index, user) in result.items.indexed) ...[
                    if (index > 0) const Divider(height: 1),
                    _UserRow(
                      user: user,
                      onTap: () async {
                        await openUser(context, widget.api, asInt(user['id']));
                        if (mounted) _reload(page: _page);
                      },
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

class _UserRow extends StatelessWidget {
  const _UserRow({required this.user, required this.onTap});
  final Json user;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tx = context.tx;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return ListTile(
      onTap: onTap,
      leading: InitialAvatar('${user['name']}'),
      title: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${user['name']}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (user['is_admin'] == true) Pill(tx.admin, tone: PillTone.brand),
          if (user['suspended'] == true) Pill(tx.suspended, tone: PillTone.bad),
          if (user['verified'] != true)
            Pill(tx.unverified, tone: PillTone.warn),
        ],
      ),
      subtitle: Text(
        '${user['email']}\n${tx.joined(formatDate(user['created_at'] as String?))}',
        style: TextStyle(color: muted, fontSize: 12),
      ),
      isThreeLine: true,
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            tx.units(asInt(user['units_remaining'])),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            tx.chats(asInt(user['conversations_count'])),
            style: TextStyle(color: muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class UserDetailPage extends StatefulWidget {
  const UserDetailPage({super.key, required this.api, required this.userId});
  final ConsoleApi api;
  final int userId;

  @override
  State<UserDetailPage> createState() => _UserDetailPageState();
}

class _UserDetailPageState extends State<UserDetailPage> {
  late Future<Json> _data = widget.api.user(widget.userId);
  bool _busy = false;

  void _reload() => setState(() {
    _data = widget.api.user(widget.userId);
  });

  Future<void> _act(Future<void> Function() action, {String? success}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await runAction(context, action, success: success);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _reload();
  }

  Future<void> _revoke(int id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final count = await widget.api.revokeUserSessions(id);
      if (mounted) showNotice(context, context.tx.devicesSignedOut(count));
    } catch (error) {
      if (mounted)
        showNotice(context, failureText(context, error), error: true);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _reload();
  }

  Future<void> _suspend(Json user) async {
    final tx = context.tx;
    final reason = await askText(
      context,
      title: tx.suspendTitle,
      body: tx.suspendBody,
      label: tx.reason,
      action: tx.suspend,
      destructive: true,
      maxLength: 200,
    );
    if (reason != null)
      await _act(() => widget.api.suspendUser(asInt(user['id']), reason));
  }

  Future<void> _adjust(Json user) async {
    final tx = context.tx;
    final amount = await askText(
      context,
      title: tx.adjustUnits,
      label: tx.unitsAmount,
      number: true,
      maxLength: 7,
      validator: (value) {
        final parsed = parseInt(value);
        return parsed == null || parsed == 0 ? tx.unitsInvalid : null;
      },
    );
    if (amount == null || !mounted) return;
    final reason = await askText(
      context,
      title: tx.adjustUnits,
      label: tx.reason,
    );
    if (reason != null)
      await _act(
        () => widget.api.adjustUnits(
          asInt(user['id']),
          parseInt(amount)!,
          reason,
        ),
      );
  }

  Future<void> _grant(Json user) async {
    final tx = context.tx;
    List<BillingPlan> plans;
    try {
      plans = await widget.api.admin.billingPlans();
    } catch (error) {
      if (mounted)
        showNotice(context, failureText(context, error), error: true);
      return;
    }
    if (!mounted) return;
    final choice = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _GrantDialog(plans: plans),
    );
    if (choice == null) return;
    await _act(() async {
      final found = await widget.api.admin.grantPlan(
        email: '${user['email']}',
        planId: choice.$1,
        reference: choice.$2,
      );
      if (!found) throw const ConsoleFailure();
    }, success: tx.planGranted);
  }

  @override
  Widget build(BuildContext context) {
    final tx = context.tx;
    return Scaffold(
      appBar: AppBar(
        title: Text(tx.userDetails),
        actions: [
          IconButton(
            tooltip: tx.refresh,
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Loader<Json>(
        future: _data,
        onRetry: _reload,
        builder: (context, user) => _body(context, user),
      ),
    );
  }

  Widget _body(BuildContext context, Json user) {
    final tx = context.tx;
    final wallet = user['wallet'] as Json;
    final usage = user['usage'] as Json;
    final subscriptions = (user['subscriptions'] as List).cast<Map>();
    final ledger = (user['ledger'] as List).cast<Map>();
    final conversations = (user['conversations'] as List).cast<Map>();
    final suspended = user['suspended'] == true;
    final isAdmin = user['is_admin'] == true;
    final id = asInt(user['id']);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  margin: const EdgeInsets.only(bottom: 16),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            InitialAvatar('${user['name']}', radius: 28),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${user['name']}',
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  SelectableText('${user['email']}'),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      if (isAdmin)
                                        Pill(tx.admin, tone: PillTone.brand),
                                      suspended
                                          ? Pill(
                                              tx.suspended,
                                              tone: PillTone.bad,
                                            )
                                          : Pill(
                                              tx.active,
                                              tone: PillTone.good,
                                            ),
                                      user['verified'] == true
                                          ? Pill(
                                              tx.verified,
                                              tone: PillTone.good,
                                            )
                                          : Pill(
                                              tx.unverified,
                                              tone: PillTone.warn,
                                            ),
                                      Pill(
                                        tx.joined(
                                          formatDate(
                                            user['created_at'] as String?,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  formatNumber(
                                    asInt(wallet['units_remaining']),
                                  ),
                                  style: const TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  tx.remainingMessages,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if (suspended && user['suspended_reason'] != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            tx.suspendedBecause('${user['suspended_reason']}'),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        Divider(
                          height: 28,
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: _busy ? null : () => _grant(user),
                              icon: const Icon(
                                Icons.workspace_premium_outlined,
                              ),
                              label: Text(tx.grantPlan),
                            ),
                            OutlinedButton.icon(
                              onPressed: _busy ? null : () => _adjust(user),
                              icon: const Icon(Icons.exposure_outlined),
                              label: Text(tx.adjustUnits),
                            ),
                            if (user['verified'] != true)
                              OutlinedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _act(
                                        () => widget.api.verifyUserEmail(id),
                                      ),
                                icon: const Icon(
                                  Icons.mark_email_read_outlined,
                                ),
                                label: Text(tx.verifyEmail),
                              ),
                            OutlinedButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _act(
                                      () => widget.api.sendPasswordReset(id),
                                      success: tx.resetSent,
                                    ),
                              icon: const Icon(Icons.lock_reset),
                              label: Text(tx.sendReset),
                            ),
                            OutlinedButton.icon(
                              onPressed: _busy ? null : () => _revoke(id),
                              icon: const Icon(Icons.devices_other_outlined),
                              label: Text(tx.signOutDevices),
                            ),
                            if (!isAdmin)
                              suspended
                                  ? OutlinedButton.icon(
                                      onPressed: _busy
                                          ? null
                                          : () => _act(
                                              () =>
                                                  widget.api.unsuspendUser(id),
                                            ),
                                      icon: const Icon(
                                        Icons.lock_open_outlined,
                                      ),
                                      label: Text(tx.unsuspend),
                                    )
                                  : OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Theme.of(context)
                                            .colorScheme
                                            .error,
                                      ),
                                      onPressed: _busy
                                          ? null
                                          : () => _suspend(user),
                                      icon: const Icon(Icons.block),
                                      label: Text(tx.suspend),
                                    ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                SectionCard(
                  title: tx.usage,
                  child: Wrap(
                    spacing: 24,
                    runSpacing: 8,
                    children: [
                      Text(tx.requestsCount(asInt(usage['requests']))),
                      Text(
                        tx.tokens(
                          asInt(usage['input_tokens']),
                          asInt(usage['output_tokens']),
                        ),
                      ),
                      Text(tx.devices(asInt(user['devices']))),
                    ],
                  ),
                ),
                SectionCard(
                  title: tx.subscriptions,
                  child: subscriptions.isEmpty
                      ? EmptyState(
                          icon: Icons.workspace_premium_outlined,
                          text: tx.noSubscriptions,
                        )
                      : Column(
                          children: [
                            for (final sub in subscriptions)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  sub['source'] == 'card'
                                      ? Icons.credit_card
                                      : Icons.payments_outlined,
                                  color: sub['active'] == true
                                      ? const Color(0xFF1E8E5A)
                                      : null,
                                ),
                                title: Text(
                                  tx.ar
                                      ? '${sub['name_ar']}'
                                      : '${sub['name_en']}',
                                ),
                                subtitle: Text(
                                  '${tx.unitsOf(asInt(sub['units_remaining']), asInt(sub['units_granted']))} · '
                                  '${sub['active'] == true ? tx.until(formatDate(sub['ends_at'] as String?)) : tx.ended} · '
                                  '${sub['source'] == 'card' ? tx.sourceCard : tx.sourceManual}${sub['source_ref'] == null ? '' : ' (${sub['source_ref']})'} · '
                                  '${formatDinar(context, asInt(sub['price_minor']))}',
                                ),
                                trailing: sub['active'] == true
                                    ? TextButton(
                                        style: TextButton.styleFrom(
                                          foregroundColor: Theme.of(context)
                                              .colorScheme
                                              .error,
                                        ),
                                        onPressed: _busy
                                            ? null
                                            : () async {
                                                final reason = await askText(
                                                  context,
                                                  title: tx.cancelSubscription,
                                                  body:
                                                      tx.cancelSubscriptionBody,
                                                  label: tx.reason,
                                                  action: tx.cancelSubscription,
                                                  destructive: true,
                                                );
                                                if (reason != null) {
                                                  await _act(
                                                    () => widget.api
                                                        .cancelSubscription(
                                                          id,
                                                          asInt(sub['id']),
                                                          reason,
                                                        ),
                                                  );
                                                }
                                              },
                                        child: Text(tx.cancelSubscription),
                                      )
                                    : Pill(tx.ended),
                              ),
                          ],
                        ),
                ),
                SectionCard(
                  title: tx.conversationsSection,
                  trailing: conversations.isEmpty
                      ? null
                      : TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => Scaffold(
                                appBar: AppBar(
                                  title: Text(
                                    tx.filteredBy('${user['email']}'),
                                  ),
                                ),
                                body: ConversationsPage(
                                  api: widget.api,
                                  userId: id,
                                ),
                              ),
                            ),
                          ),
                          child: Text(tx.viewConversations),
                        ),
                  child: conversations.isEmpty
                      ? EmptyState(
                          icon: Icons.chat_bubble_outline,
                          text: tx.noConversations,
                        )
                      : Column(
                          children: [
                            for (final chat in conversations)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.chat_bubble_outline),
                                title: Text(
                                  '${chat['title']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  '${tx.messagesCount(asInt(chat['messages_count']))} · ${formatDateTime(chat['updated_at'] as String?)}',
                                ),
                                onTap: () => openConversation(
                                  context,
                                  widget.api,
                                  asInt(chat['id']),
                                ),
                              ),
                          ],
                        ),
                ),
                SectionCard(
                  title: tx.ledger,
                  child: ledger.isEmpty
                      ? EmptyState(
                          icon: Icons.receipt_long_outlined,
                          text: tx.noLedger,
                        )
                      : Column(
                          children: [
                            for (final entry in ledger)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(switch (entry['kind']) {
                                  'grant' => tx.ledgerGrant,
                                  'consume' => tx.ledgerConsume,
                                  'refund' => tx.ledgerRefund,
                                  'adjust' => tx.ledgerAdjust,
                                  'cancel' => tx.ledgerCancel,
                                  _ => '${entry['kind']}',
                                }),
                                subtitle: Text(
                                  '${entry['reason']} · ${formatDateTime(entry['created_at'] as String?)}',
                                ),
                                trailing: Text(
                                  '${asInt(entry['units']) > 0 ? '+' : ''}${entry['units']}',
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: asInt(entry['units']) > 0
                                        ? const Color(0xFF1E8E5A)
                                        : Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _GrantDialog extends StatefulWidget {
  const _GrantDialog({required this.plans});
  final List<BillingPlan> plans;

  @override
  State<_GrantDialog> createState() => _GrantDialogState();
}

class _GrantDialogState extends State<_GrantDialog> {
  late int? _plan = widget.plans.isEmpty ? null : widget.plans.first.id;
  final _reference = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tx = context.tx;
    return AlertDialog(
      title: Text(tx.grantPlan),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 320, maxWidth: 420),
        child: widget.plans.isEmpty
            ? Text(tx.noPlans)
            : Form(
                key: _form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<int>(
                      initialValue: _plan,
                      decoration: InputDecoration(labelText: tx.choosePlan),
                      items: [
                        for (final plan in widget.plans)
                          DropdownMenuItem(
                            value: plan.id,
                            child: Text(
                              '${tx.ar ? plan.nameAr : plan.nameEn} · ${formatDinar(context, plan.priceMinor)} · ${tx.units(plan.messageUnits)}',
                            ),
                          ),
                      ],
                      onChanged: (value) => setState(() => _plan = value),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _reference,
                      maxLength: 80,
                      decoration: InputDecoration(
                        labelText: tx.paymentReference,
                      ),
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? tx.reasonRequired
                          : null,
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tx.cancel),
        ),
        if (widget.plans.isNotEmpty)
          FilledButton(
            onPressed: () {
              if (_plan != null && _form.currentState!.validate()) {
                Navigator.pop(context, (_plan!, _reference.text.trim()));
              }
            },
            child: Text(tx.grantPlan),
          ),
      ],
    );
  }
}
