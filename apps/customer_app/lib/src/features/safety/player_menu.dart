import 'package:api_client/api_client.dart';
import 'package:flutter/material.dart';

import '../study/study_common.dart';
import 'report_sheet.dart';

/// The ⋮ menu on another student's row (leaderboard, challenge): «بلّغ» and
/// «احظر» (App Store 1.2). [onBlocked] reloads the list without them.
class PlayerMenu extends StatelessWidget {
  const PlayerMenu({
    super.key,
    required this.api,
    required this.player,
    required this.nickname,
    required this.onBlocked,
  });

  final ChatFlexApiClient api;

  /// The row's opaque `player` token from the server.
  final String player;
  final String nickname;
  final VoidCallback onBlocked;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: ValueKey('player-menu-$nickname'),
      tooltip: tr(context, 'خيارات', 'Options'),
      icon: const Icon(Icons.more_vert_rounded, size: 20),
      onSelected: (value) =>
          value == 'block' ? _block(context) : _report(context),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'report',
          child: ListTile(
            leading: const Icon(Icons.outlined_flag_rounded),
            title: Text(tr(context, 'بلّغ', 'Report')),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'block',
          child: ListTile(
            leading: const Icon(Icons.block_rounded),
            title: Text(tr(context, 'احظر', 'Block')),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  Future<void> _report(BuildContext context) async {
    final choice = await showReportSheet(context, offerBlock: true);
    if (choice == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final failed = tr(
      context,
      'ما نجحش، جرّب مرة ثانية.',
      'That did not work, try again.',
    );
    try {
      final thanks = await api.reportPlayer(
        player,
        choice.reason,
        note: choice.note,
        block: choice.block,
      );
      if (context.mounted) showReportSent(context, thanks);
      if (choice.block) onBlocked();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  Future<void> _block(BuildContext context) async {
    if (!await confirmBlock(context, nickname) || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final failed = tr(
      context,
      'ما نجحش، جرّب مرة ثانية.',
      'That did not work, try again.',
    );
    try {
      final done = await api.blockPlayer(player);
      messenger.showSnackBar(SnackBar(content: Text(done)));
      onBlocked();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }
}

/// «المحظورين»: the students this account blocked, to unblock again.
class BlockedPlayersScreen extends StatefulWidget {
  const BlockedPlayersScreen({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<BlockedPlayersScreen> createState() => _BlockedPlayersScreenState();
}

class _BlockedPlayersScreenState extends State<BlockedPlayersScreen> {
  List<Map<String, dynamic>>? _rows;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.api.blockedPlayers();
      if (mounted) setState(() => _rows = rows);
    } catch (_) {
      if (mounted) setState(() => _rows = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'المحظورين', 'Blocked people'))),
      body: rows == null
          ? const Center(child: CircularProgressIndicator())
          : rows.isEmpty
          ? Center(
              child: Text(
                tr(context, 'ما حظرت حد.', 'You have not blocked anyone.'),
              ),
            )
          : ListView(
              children: [
                for (final row in rows)
                  ListTile(
                    leading: const Icon(Icons.block_rounded),
                    title: Text(row['nickname'] as String? ?? ''),
                    trailing: TextButton(
                      key: ValueKey('unblock-${row['id']}'),
                      onPressed: () async {
                        await widget.api.unblockPlayer(row['id'] as int);
                        _load();
                      },
                      child: Text(tr(context, 'إلغاء الحظر', 'Unblock')),
                    ),
                  ),
              ],
            ),
    );
  }
}
