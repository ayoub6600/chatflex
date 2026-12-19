import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'share_reply.dart';

/// «شارك الدردشة»: links look like `https://chatflex…/s/TOKEN`. A friend
/// opens one on the web (`/app/?share=TOKEN`), or sends it in any chat in
/// the app, and the chat becomes theirs to continue.
class SharedChatLink {
  SharedChatLink._();

  static final _link = RegExp(r'https?://[^\s/]+/s/([A-Za-z0-9]{16,32})\b');
  static final _token = RegExp(r'^[A-Za-z0-9]{16,32}$');
  static const _key = 'chatflex_pending_shared_chat';

  /// The token of a shared-chat link in [text], if there is one.
  static String? tokenIn(String text) => _link.firstMatch(text)?.group(1);

  /// The `share` token in the web app's address, if it looks right.
  static String? tokenInAddress(Uri address) {
    final token = address.queryParameters['share']?.trim();
    return token != null && _token.hasMatch(token) ? token : null;
  }

  /// Remembers the token from the page address (web) until sign-in.
  static Future<void> capture(Uri address) async {
    final token = tokenInAddress(address);
    if (token == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, token);
  }

  /// The remembered token, forgotten once read.
  static Future<String?> take() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_key);
    if (token != null) await prefs.remove(_key);
    return token;
  }
}

/// The sheet after «شارك الدردشة»: send the link, copy it, or stop sharing.
Future<void> showShareChat(
  BuildContext context, {
  required String url,
  required Future<void> Function() stop,
  required ShareSender send,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  backgroundColor: Colors.transparent,
  builder: (sheetContext) {
    final l10n = sheetContext.l10n;
    final scheme = Theme.of(sheetContext).colorScheme;
    return GlassSheet(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.forum_rounded, color: ChatFlexColors.orange),
                  const SizedBox(width: 8),
                  Text(
                    l10n.shareChatTitle,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                l10n.shareChatBody,
                style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: scheme.onSurface.withValues(alpha: .06),
                ),
                child: Text(
                  url,
                  key: const ValueKey('share-chat-url'),
                  textDirection: TextDirection.ltr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              const SizedBox(height: 14),
              Builder(
                builder: (buttonContext) => FilledButton.icon(
                  key: const ValueKey('share-chat-send'),
                  onPressed: () {
                    final box = buttonContext.findRenderObject() as RenderBox?;
                    send(
                      text: url,
                      origin: box == null
                          ? null
                          : box.localToGlobal(Offset.zero) & box.size,
                    );
                  },
                  icon: const Icon(Icons.ios_share_rounded),
                  label: Text(l10n.shareChatSend),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('share-chat-copy'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: url));
                  ScaffoldMessenger.of(sheetContext)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(content: Text(l10n.shareChatCopied)),
                    );
                },
                icon: const Icon(Icons.link_rounded),
                label: Text(l10n.shareChatCopy),
              ),
              TextButton(
                key: const ValueKey('share-chat-stop'),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(sheetContext);
                  Navigator.pop(sheetContext);
                  try {
                    await stop();
                    messenger.showSnackBar(
                      SnackBar(content: Text(l10n.shareChatStopped)),
                    );
                  } catch (_) {
                    messenger.showSnackBar(
                      SnackBar(content: Text(l10n.shareChatFailed)),
                    );
                  }
                },
                child: Text(
                  l10n.shareChatStop,
                  style: TextStyle(color: scheme.error),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  },
);
