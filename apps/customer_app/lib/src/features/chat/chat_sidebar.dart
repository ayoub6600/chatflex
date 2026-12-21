import 'dart:async';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import '../../core/store_policy.dart';
import '../octopus/octopus_store.dart';
import '../study/study_common.dart';
import '../usage/balance_orb.dart';
import 'chat_folders.dart';
import 'pictures.dart';

/// The chats panel: new chat, search right in the panel, the chats (pull
/// down to refresh), the wallet, and the account at the bottom.
class ChatSidebar extends StatefulWidget {
  const ChatSidebar({
    super.key,
    required this.api,
    required this.user,
    required this.history,
    required this.selectedId,
    required this.unitsLeft,
    required this.lowBalance,
    required this.guestPreview,
    required this.onNewChat,
    required this.onOpen,
    required this.onManage,
    required this.onRefresh,
    required this.onWallet,
    required this.onAccount,
    required this.onSettings,
    this.onStudy,
    this.onMarket,
    this.unitsTotal = 0,
    this.octopus,
    this.onOctopus,
    this.onExpenses,
    this.onTasks,
  });

  final ChatFlexApiClient api;
  final Map<String, dynamic>? user;
  final List<Map<String, dynamic>> history;
  final int? selectedId;
  final int? unitsLeft;
  final bool lowBalance;

  /// The first line of a visitor's chat (not saved on the server).
  final String? guestPreview;
  final VoidCallback onNewChat;
  final void Function(int id) onOpen;
  final void Function(Map<String, dynamic> chat, String action) onManage;
  final Future<void> Function() onRefresh;
  final VoidCallback onWallet;
  final VoidCallback onAccount;
  final VoidCallback onSettings;

  /// «وضع الدراسة»; null hides it (visitors).
  final VoidCallback? onStudy;

  /// Opens «سوق اليوم» (dollar, gold, fuel).
  final VoidCallback? onMarket;

  /// Messages the active plans started with, for the balance orb.
  final int unitsTotal;

  /// «أخطبوطي»: the customer's octopus and its dressing room.
  final OctopusStore? octopus;
  final VoidCallback? onOctopus;

  /// «مصاريفي»: receipts and the monthly budget (signed in only).
  final VoidCallback? onExpenses;

  /// Opens «مهامي» (background tasks); null hides it (visitors).
  final VoidCallback? onTasks;

  @override
  State<ChatSidebar> createState() => _ChatSidebarState();
}

class _ChatSidebarState extends State<ChatSidebar> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>>? _results;
  bool _searching = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _query(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      setState(() {
        _results = null;
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final found = await widget.api.conversations(query: query);
        if (mounted && _search.text.trim() == query) {
          setState(() {
            _results = found;
            _searching = false;
          });
        }
      } catch (_) {
        if (mounted) setState(() => _searching = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final signedIn = widget.user != null;
    final chats = _results ?? widget.history;
    final pinned = _results == null
        ? chats.where((chat) => chat['pinned'] == true).toList()
        : const <Map<String, dynamic>>[];
    final others = _results == null
        ? chats
              .where((chat) => chat['pinned'] != true && folderOf(chat) == null)
              .toList()
        : chats;
    final folders = _results == null ? foldersIn(chats) : const <String>[];
    final now = DateTime.now();

    return SizedBox(
      width: 300,
      child: Material(
        color: scheme.surfaceContainerLow,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                child: Row(
                  children: [
                    ChatFlexMark(size: 36),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'ChatFlex',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 19,
                        ),
                      ),
                    ),
                    IconButton.filledTonal(
                      key: const ValueKey('sidebar-new-chat'),
                      tooltip: l10n.newConversation,
                      onPressed: widget.onNewChat,
                      icon: const Icon(Icons.edit_square, size: 20),
                    ),
                  ],
                ),
              ),
              if (signedIn)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: TextField(
                    key: const ValueKey('sidebar-search'),
                    controller: _search,
                    onChanged: _query,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: l10n.searchInChats,
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _search.clear();
                                _query('');
                              },
                            ),
                      filled: true,
                      fillColor: scheme.surfaceContainerHighest.withValues(
                        alpha: .7,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              if (widget.onStudy != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                  child: ListTile(
                    key: const ValueKey('sidebar-study'),
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    leading: const Icon(
                      Icons.school_rounded,
                      color: ChatFlexColors.orange,
                    ),
                    title: Text(
                      tr(context, 'وضع الدراسة', 'Study mode'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      tr(
                        context,
                        'شرح، امتحانات وملخصات',
                        'Explain, exams, summaries',
                      ),
                    ),
                    onTap: widget.onStudy,
                  ),
                ),
              if (_searching)
                const LinearProgressIndicator(minHeight: 2)
              else
                const SizedBox(height: 2),
              Expanded(
                child: RefreshIndicator(
                  color: ChatFlexColors.orange,
                  onRefresh: signedIn ? widget.onRefresh : () async {},
                  child: ListView(
                    key: const ValueKey('sidebar-chats'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    children: [
                      if (!signedIn)
                        widget.guestPreview == null
                            ? _hint(context, l10n.conversationPlaceholder)
                            : _tile(context, null, widget.guestPreview!)
                      else if (chats.isEmpty)
                        _hint(
                          context,
                          _results != null
                              ? l10n.noSearchResults
                              : l10n.noSavedConversations,
                        )
                      else ...[
                        if (pinned.isNotEmpty)
                          _header(context, tr(context, 'مثبّتة', 'Pinned')),
                        for (final chat in pinned) _chat(context, chat),
                        for (final folder in folders)
                          _folder(
                            context,
                            folder,
                            chats
                                .where(
                                  (chat) =>
                                      chat['pinned'] != true &&
                                      folderOf(chat) == folder,
                                )
                                .toList(),
                          ),
                        for (final (index, chat) in others.indexed) ...[
                          if (_results == null &&
                              (index == 0 ||
                                  chatAgeLabel(
                                        context,
                                        others[index - 1]['updated_at'],
                                        now,
                                      ) !=
                                      chatAgeLabel(
                                        context,
                                        chat['updated_at'],
                                        now,
                                      )))
                            _header(
                              context,
                              chatAgeLabel(context, chat['updated_at'], now),
                            ),
                          _chat(context, chat),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              if (widget.onMarket != null)
                ListTile(
                  key: const ValueKey('sidebar-market'),
                  dense: true,
                  leading: const Icon(
                    Icons.query_stats_rounded,
                    color: ChatFlexColors.orange,
                  ),
                  title: Text(
                    l10n.marketTitle,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  onTap: widget.onMarket,
                ),
              if (widget.onOctopus != null)
                ListTile(
                  key: const ValueKey('sidebar-octopus'),
                  dense: true,
                  leading: SizedBox.square(
                    dimension: 26,
                    child: widget.octopus == null
                        ? const Icon(Icons.face_rounded)
                        : ValueListenableBuilder<OctopusLook>(
                            valueListenable: widget.octopus!,
                            builder: (context, look, _) => OverflowBox(
                              maxHeight: 36,
                              child: OctopusCharacter(
                                mood: OctopusMood.idle,
                                size: 30,
                                look: look,
                              ),
                            ),
                          ),
                  ),
                  title: Text(
                    l10n.myOctopus,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  onTap: widget.onOctopus,
                ),
              if (widget.onExpenses != null)
                ListTile(
                  key: const ValueKey('sidebar-expenses'),
                  dense: true,
                  leading: const Icon(
                    Icons.account_balance_wallet_outlined,
                    color: ChatFlexColors.orange,
                  ),
                  title: Text(
                    Localizations.localeOf(context).languageCode == 'ar'
                        ? 'مصاريفي'
                        : 'My spending',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  onTap: widget.onExpenses,
                ),
              if (widget.onTasks != null)
                ListTile(
                  key: const ValueKey('sidebar-tasks'),
                  dense: true,
                  leading: const Icon(
                    Icons.auto_mode_rounded,
                    color: ChatFlexColors.orange,
                  ),
                  title: const Text(
                    'مهامي',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  onTap: widget.onTasks,
                ),
              if (signedIn) _wallet(context),
              if (signedIn)
                ListTile(
                  key: const ValueKey('album-button'),
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('ألبومي'),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (context) => AlbumPage(api: widget.api),
                    ),
                  ),
                ),
              const Divider(height: 1),
              _account(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hint(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.all(16),
    child: Text(
      text,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );

  /// A small grey header over a group of chats («اليوم», «مثبّتة»…).
  Widget _header(BuildContext context, String text) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(12, 14, 12, 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  /// Folders the customer opened or closed in this panel.
  final _closedFolders = <String>{};

  Widget _folder(
    BuildContext context,
    String name,
    List<Map<String, dynamic>> chats,
  ) {
    if (chats.isEmpty) return const SizedBox.shrink();
    final open = !_closedFolders.contains(name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          key: ValueKey('folder-$name'),
          dense: true,
          contentPadding: const EdgeInsetsDirectional.only(start: 12, end: 8),
          minLeadingWidth: 18,
          leading: Icon(
            open ? Icons.folder_open_rounded : Icons.folder_rounded,
            size: 20,
            color: ChatFlexColors.orange,
          ),
          title: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${chats.length}',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              Icon(
                open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                size: 20,
              ),
            ],
          ),
          onTap: () => setState(
            () => open ? _closedFolders.add(name) : _closedFolders.remove(name),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 14),
            child: Column(
              children: [for (final chat in chats) _chat(context, chat)],
            ),
          ),
      ],
    );
  }

  Widget _chat(BuildContext context, Map<String, dynamic> chat) {
    final id = chat['id'] as int;
    final pinned = chat['pinned'] == true;
    final l10n = context.l10n;
    return _tile(
      context,
      id,
      chat['title'] as String,
      pinned: pinned,
      menu: PopupMenuButton<String>(
        key: ValueKey('conversation-menu-$id'),
        tooltip: l10n.conversationOptions,
        icon: const Icon(Icons.more_horiz_rounded, size: 20),
        onSelected: (action) => widget.onManage(chat, action),
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'pin',
            child: Text(pinned ? l10n.unpinConversation : l10n.pinConversation),
          ),
          PopupMenuItem(value: 'rename', child: Text(l10n.renameConversation)),
          if (StorePolicy.chatSharing)
            PopupMenuItem(
              key: ValueKey('conversation-share-$id'),
              value: 'share',
              child: Text(l10n.shareChat),
            ),
          PopupMenuItem(
            key: ValueKey('conversation-folder-$id'),
            value: 'folder',
            child: Text(
              folderOf(chat) == null
                  ? tr(context, 'حطها في مجلد', 'Move to folder')
                  : tr(context, 'بدّل المجلد', 'Change folder'),
            ),
          ),
          PopupMenuItem(
            value: 'delete',
            child: Text(
              l10n.deleteConversation,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    int? id,
    String title, {
    bool pinned = false,
    Widget? menu,
  }) {
    final selected = id != null && id == widget.selectedId;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: ListTile(
        key: id == null ? null : ValueKey('conversation-$id'),
        dense: true,
        selected: selected,
        selectedColor: Theme.of(context).colorScheme.onSurface,
        selectedTileColor: ChatFlexColors.orange.withValues(alpha: .14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsetsDirectional.only(start: 12, end: 2),
        leading: pinned
            ? const Icon(
                Icons.push_pin_rounded,
                size: 18,
                color: ChatFlexColors.orange,
              )
            : null,
        minLeadingWidth: 18,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        trailing: menu,
        onTap: id == null ? null : () => widget.onOpen(id),
      ),
    );
  }

  Widget _wallet(BuildContext context) {
    final l10n = context.l10n;
    final units = widget.unitsLeft;
    final warn = widget.lowBalance || units == 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('wallet-button'),
          borderRadius: BorderRadius.circular(16),
          onTap: widget.onWallet,
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                colors: [
                  ChatFlexColors.orange.withValues(alpha: .22),
                  ChatFlexColors.orange.withValues(alpha: .08),
                ],
              ),
              border: Border.all(
                color: ChatFlexColors.orange.withValues(alpha: .3),
              ),
            ),
            child: Row(
              children: [
                // The balance as a living orb; the numbers are one tap away.
                BalanceOrb(
                  key: const ValueKey('balance-orb'),
                  left: units,
                  total: widget.unitsTotal,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.wallet,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        units == null
                            ? (StorePolicy.purchases
                                  ? l10n.paymentMethodsHint
                                  : l10n.usagePlanHint)
                            : warn
                            ? l10n.walletWithBalance(units)
                            : l10n.balanceTapForDetails,
                        key: const ValueKey('balance-label'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: warn
                              ? Colors.red.shade400
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _account(BuildContext context) {
    final l10n = context.l10n;
    final user = widget.user;
    final name = user == null ? l10n.signIn : '${user['name'] ?? ''}';
    return ListTile(
      key: const ValueKey('sidebar-account'),
      contentPadding: const EdgeInsetsDirectional.only(start: 14, end: 6),
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: ChatFlexColors.orange,
        foregroundColor: Colors.white,
        child: user == null
            ? const Icon(Icons.person_outline, size: 20)
            : Text(
                name.isEmpty ? '؟' : name.characters.first.toUpperCase(),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
      ),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        user == null ? l10n.saveConversations : l10n.manageSession,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: widget.onAccount,
      trailing: IconButton(
        key: const ValueKey('sidebar-settings'),
        tooltip: l10n.settings,
        onPressed: widget.onSettings,
        icon: const Icon(Icons.settings_outlined),
      ),
    );
  }
}
