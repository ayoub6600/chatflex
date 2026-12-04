import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'console_api.dart';
import 'users_page.dart';
import 'widgets.dart';

Future<void> openConversation(BuildContext context, ConsoleApi api, int id) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ConversationView(api: api, conversationId: id),
      ),
    );

class ConversationsPage extends StatefulWidget {
  const ConversationsPage({super.key, required this.api, this.userId});
  final ConsoleApi api;
  final int? userId;

  @override
  State<ConversationsPage> createState() => _ConversationsPageState();
}

class _ConversationsPageState extends State<ConversationsPage> {
  String _search = '';
  int _page = 1;
  late Future<PageResult> _data = _load();

  Future<PageResult> _load() => widget.api.conversations(
    search: _search,
    userId: widget.userId,
    page: _page,
  );

  void _reload({int page = 1}) => setState(() {
    _page = page;
    _data = _load();
  });

  @override
  Widget build(BuildContext context) {
    final tx = context.tx;
    return ConsolePage(
      title: tx.conversationsTitle,
      intro: tx.conversationsIntro,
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
          hint: tx.searchConversations,
          onSearch: (value) {
            _search = value;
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
                      icon: Icons.forum_outlined,
                      text: tx.noConversationsFound,
                    ),
                  for (final (index, chat) in result.items.indexed) ...[
                    if (index > 0) const Divider(height: 1),
                    ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.chat_bubble_outline, size: 20),
                      ),
                      title: Text(
                        '${chat['title']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${(chat['user'] as Map)['email']} · ${tx.messagesCount(asInt(chat['messages_count']))} · ${formatDateTime(chat['updated_at'] as String?)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: asInt(chat['pending_escalations']) > 0
                          ? Pill(
                              tx.waitingQuestions(
                                asInt(chat['pending_escalations']),
                              ),
                              tone: PillTone.brand,
                            )
                          : const Icon(Icons.chevron_right),
                      onTap: () => openConversation(
                        context,
                        widget.api,
                        asInt(chat['id']),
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
}

class ConversationView extends StatefulWidget {
  const ConversationView({
    super.key,
    required this.api,
    required this.conversationId,
  });
  final ConsoleApi api;
  final int conversationId;

  @override
  State<ConversationView> createState() => _ConversationViewState();
}

class _ConversationViewState extends State<ConversationView> {
  late Future<Json> _data = widget.api.conversation(widget.conversationId);

  void _reload() => setState(() {
    _data = widget.api.conversation(widget.conversationId);
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: _data,
    builder: (context, snapshot) {
      final chat = snapshot.data;
      final user = chat?['user'] as Map?;
      return Scaffold(
        appBar: AppBar(
          title: Text(
            chat == null ? context.tx.conversationsTitle : '${chat['title']}',
          ),
          actions: [
            if (user != null)
              TextButton.icon(
                onPressed: () =>
                    openUser(context, widget.api, asInt(user['id'])),
                icon: const Icon(Icons.person_outline),
                label: Text(context.tx.openCustomer),
              ),
            IconButton(
              tooltip: context.tx.refresh,
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: snapshot.connectionState != ConnectionState.done
            ? const Center(child: CircularProgressIndicator())
            : snapshot.hasError
            ? ErrorState(onRetry: _reload)
            : _messages(context, chat!),
      );
    },
  );

  Widget _messages(BuildContext context, Json chat) {
    final messages = (chat['messages'] as List).cast<Map>();
    final user = chat['user'] as Map;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: Pill(
                '${user['name']} · ${user['email']}',
                icon: Icons.person_outline,
              ),
            ),
            const SizedBox(height: 16),
            if (messages.isEmpty)
              EmptyState(
                icon: Icons.forum_outlined,
                text: context.tx.noConversations,
              ),
            for (final message in messages) _bubble(context, message),
          ],
        ),
      ),
    );
  }

  Widget _bubble(BuildContext context, Map message) {
    final fromCustomer = message['role'] == 'user';
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: fromCustomer
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 5),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: fromCustomer
                ? scheme.surfaceContainerHighest
                : ChatFlexColors.orange.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${fromCustomer ? context.tx.customer : context.tx.assistant}'
                '${message['provider'] == null ? '' : ' · ${context.tx.providerName(message['provider'] as String?)}'}'
                ' · ${formatDateTime(message['created_at'] as String?)}',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              SelectableText('${message['content']}'),
            ],
          ),
        ),
      ),
    );
  }
}
