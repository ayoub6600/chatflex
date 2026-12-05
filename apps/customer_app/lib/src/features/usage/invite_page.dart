import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// What "invite a friend" needs from the server.
class ReferralAccess {
  const ReferralAccess({required this.load, required this.join});

  final Future<Map<String, dynamic>> Function() load;

  /// Enters a friend's code. Returns null when it worked, or the error code.
  final Future<String?> Function(String code) join;
}

/// Your invite code to share, what your friends' subscriptions earned you
/// (one line per friend), and a box to enter the code of the friend who
/// invited you.
class InvitePage extends StatefulWidget {
  const InvitePage({super.key, required this.access});

  final ReferralAccess access;

  @override
  State<InvitePage> createState() => _InvitePageState();
}

class _InvitePageState extends State<InvitePage> {
  late Future<Map<String, dynamic>> _info = widget.access.load();
  final _code = TextEditingController();
  bool _joining = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.copied)));
  }

  Future<void> _join() async {
    final code = _code.text.trim();
    if (code.isEmpty || _joining) return;
    final l10n = context.l10n;
    setState(() {
      _joining = true;
      _error = null;
    });
    String? problem;
    try {
      problem = await widget.access.join(code);
    } catch (_) {
      problem = 'failed';
    }
    if (!mounted) return;
    setState(() {
      _joining = false;
      _error = switch (problem) {
        null => null,
        'referral_unknown' => l10n.inviteCodeUnknown,
        'referral_self' => l10n.inviteCodeSelf,
        'referral_closed' || 'referral_used' => l10n.inviteCodeClosed,
        _ => l10n.requestFailed,
      };
      if (problem == null) _info = widget.access.load();
    });
    if (problem == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.inviteJoined)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.inviteFriends)),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _info,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => setState(() => _info = widget.access.load()),
                child: Text(l10n.retry),
              ),
            );
          }
          final info = snapshot.data;
          if (info == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final code = info['code'] as String;
          final percent = (info['percent'] as num?) ?? 1;
          final months = (info['months'] as num?)?.toInt() ?? 3;
          final earned = (info['earned_minor'] as num?)?.toInt() ?? 0;
          final earnings = (info['earnings'] as List?) ?? const [];
          final message = l10n.inviteShareEarn(code);
          String dinars(int minor) =>
              '${(minor / 1000).toStringAsFixed(minor % 1000 == 0 ? 0 : 3)} د.ل';
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Center(child: ChatFlexMark(size: 72)),
              const SizedBox(height: 12),
              Text(
                l10n.inviteEarnIntro(
                  percent == percent.roundToDouble()
                      ? percent.toInt().toString()
                      : percent.toString(),
                  months,
                ),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(height: 1.5),
              ),
              const SizedBox(height: 20),
              GlassPanel(
                borderRadius: BorderRadius.circular(22),
                padding: const EdgeInsets.all(18),
                tint: ChatFlexColors.orange,
                child: Column(
                  children: [
                    Text(l10n.yourInviteCode, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 6),
                    SelectableText(
                      code,
                      key: const ValueKey('invite-code'),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                        letterSpacing: 3,
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      key: const ValueKey('invite-copy'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: () => _copy(message),
                      icon: const Icon(Icons.copy_rounded),
                      label: Text(l10n.inviteCopyMessage),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.inviteStatsPaid(
                        (info['invited'] as num?)?.toInt() ?? 0,
                        (info['rewarded'] as num?)?.toInt() ?? 0,
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              // What each friend's subscriptions earned you.
              GlassPanel(
                key: const ValueKey('invite-earnings'),
                borderRadius: BorderRadius.circular(22),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l10n.inviteEarned, style: theme.textTheme.bodySmall),
                    Text(
                      dinars(earned),
                      key: const ValueKey('invite-earned'),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w900,
                        color: ChatFlexColors.orange,
                      ),
                    ),
                    if (((info['pending_minor'] as num?)?.toInt() ?? 0) > 0)
                      Text(
                        l10n.inviteEarnedPending,
                        style: theme.textTheme.bodySmall,
                      ),
                    const SizedBox(height: 8),
                    if (earnings.isEmpty)
                      Text(
                        l10n.inviteNoEarnings,
                        style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    else
                      for (final row in earnings.cast<Map>())
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.person_outline_rounded),
                          title: Text('${row['friend']}'),
                          subtitle: Text(
                            l10n.inviteEarningLine(
                              (row['payments'] as num?)?.toInt() ?? 0,
                              '${row['until'] ?? ''}',
                            ),
                          ),
                          trailing: Text(
                            dinars((row['amount_minor'] as num?)?.toInt() ?? 0),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                  ],
                ),
              ),
              if (info['can_enter_code'] == true) ...[
                const SizedBox(height: 24),
                Text(
                  l10n.inviteEnterTitle,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('invite-friend-code'),
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    hintText: 'CF…',
                    errorText: _error,
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _join(),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  key: const ValueKey('invite-join'),
                  onPressed: _joining ? null : _join,
                  child: Text(l10n.inviteJoin),
                ),
              ] else if (info['joined_with_code'] == true) ...[
                const SizedBox(height: 16),
                Text(
                  l10n.inviteJoinedNote,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
