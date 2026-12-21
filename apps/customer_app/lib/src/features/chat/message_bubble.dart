import 'dart:convert';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'picture_save.dart';
import 'picture_viewer.dart';
import 'pictures.dart';
import 'rich_reply.dart';

/// One chat bubble. The octopus and its replies always sit on the LEFT and the
/// customer's messages on the RIGHT, whatever the language direction, like
/// every familiar messenger. Text inside a bubble keeps its own direction.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.fromUser,
    required this.text,
    this.extras = const [],
    this.actions,
    this.image,
    this.typing = false,
    this.thinking = false,
    this.reaction,
    this.thoughts,
    this.thoughtSeconds,
  });

  /// «تفكير عميق»: what the model thought before answering. Shown live while
  /// it thinks, then folded above the reply («فكّر 12 ثانية»).
  final String? thoughts;
  final int? thoughtSeconds;

  /// The octopus's emoji on the customer's message, like a friend's «لايك».
  final String? reaction;

  /// The reply while the model is still writing: hides the `[[…]]` notes
  /// meant for the server, including one that is only half written.
  static String whileWriting(String raw) {
    var text = raw.replaceAll(RegExp(r'\[\[[^\]]*\]\]'), '');
    final open = text.indexOf('[[');
    if (open >= 0) text = text.substring(0, open);
    if (text.endsWith('[')) text = text.substring(0, text.length - 1);
    return text.trimLeft();
  }

  /// The octopus is writing: three moving dots instead of the text (the
  /// text stays for screen readers).
  final bool typing;

  /// While typing, say in words that it is thinking (a hard ask takes longer).
  final bool thinking;

  final bool fromUser;
  final String text;
  final List<Widget> extras;
  final Widget? actions;

  /// A photo shown above the text (customer messages).
  final Widget? image;

  /// `[[DRAW:…]]` in a reply: a picture the octopus is still drawing.
  static final drawing = RegExp(r'\n*\[\[DRAW:[^\]\n]*\]\]');

  /// Whether the pending `[[DRAW:…]]` job is a file (PDF, slides, a page…)
  /// rather than a picture.
  static bool makesFile(String content) {
    final match = RegExp(r'\[\[DRAW:([A-Za-z0-9_\-]+)\]\]').firstMatch(content);
    if (match == null) return false;
    try {
      final job = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(match.group(1)!))),
      );
      return job is Map && job['file'] is String;
    } on FormatException {
      return false;
    }
  }

  /// `[[DREW:…]]` and other notes kept in a reply for the octopus, not shown.
  static final _notes = RegExp(r'\n*\[\[[A-Z]+:[^\]\n]*\]\]');

  /// `![title](https://…)` lines in a reply: pictures the octopus shows.
  static final _picture = RegExp(
    r'\n*!\[([^\]\n]{0,300})\]\((https://[^\s)]+)\)',
  );

  /// The reply as a person reads it: no notes for the server (the English
  /// drawing prompt) and no picture links. Used to copy, read aloud and share.
  static String readable(String text) => RichReply.plain(
    text
        .replaceAll(_notes, '')
        .replaceAll(drawing, '')
        .replaceAll(_picture, '')
        .trim(),
  );

  /// The pictures in a reply, at the address they were drawn or found.
  static List<Uri> pictureUrls(String text) => [
    for (final m in _picture.allMatches(text)) Uri.parse(m.group(2)!),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pictures = fromUser
        ? const <RegExpMatch>[]
        : _picture.allMatches(text).toList();
    final cleaned = fromUser ? text : text.replaceAll(_notes, '').trimRight();
    final shown = pictures.isEmpty
        ? cleaned
        : cleaned.replaceAll(_picture, '').trimRight();
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 560),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: fromUser
            ? ChatFlexColors.orange.withValues(alpha: .13)
            : scheme.surfaceContainer.withValues(alpha: .62),
        border: Border.all(
          color: fromUser
              ? ChatFlexColors.orange.withValues(alpha: .22)
              : Colors.white.withValues(alpha: .10),
        ),
        // The small corner points at whoever spoke.
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(20),
          topRight: const Radius.circular(20),
          bottomLeft: Radius.circular(fromUser ? 20 : 6),
          bottomRight: Radius.circular(fromUser ? 6 : 20),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ?image,
          if (!fromUser && (thoughts ?? '').trim().isNotEmpty)
            ThinkingPanel(
              thoughts: thoughts!,
              seconds: thoughtSeconds,
              live: typing,
            ),
          if (typing && thinking && (thoughts ?? '').trim().isNotEmpty)
            const SizedBox.shrink()
          else if (typing && thinking)
            Semantics(
              label: text,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const TypingDots(),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (typing)
            Semantics(label: text, child: const TypingDots())
          else if (!fromUser && RichReply.hasRich(shown))
            RichReply(shown, style: const TextStyle(height: 1.55))
          else
            LinkText(shown, style: const TextStyle(height: 1.55)),
          if (pictures.isNotEmpty)
            PictureGallery(
              pictures: [
                for (final picture in pictures)
                  (
                    title: picture.group(1) ?? '',
                    url: Uri.parse(picture.group(2)!),
                  ),
              ],
            ),
          ...extras,
        ],
      ),
    );
    if (fromUser) {
      return Align(
        key: const ValueKey('bubble-user'),
        alignment: Alignment.centerRight,
        child: Padding(
          padding: EdgeInsets.only(
            left: 36,
            bottom: reaction == null ? 14 : 24,
          ),
          child: reaction == null
              ? bubble
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    bubble,
                    Positioned(
                      left: 10,
                      bottom: -16,
                      child: _Reaction(reaction!),
                    ),
                  ],
                ),
        ),
      );
    }
    return Align(
      key: const ValueKey('bubble-assistant'),
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(right: 24, bottom: 14),
        child: Row(
          textDirection: TextDirection.ltr,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 2),
              child: ChatFlexMark(
                size: 28,
                backgroundColor: ChatFlexColors.carbon,
              ),
            ),
            Flexible(
              child: Column(
                textDirection: TextDirection.ltr,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [bubble, ?actions],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Copy and edit under the customer's newest message, on the same side as
/// the bubble.
class UserMessageActions extends StatelessWidget {
  const UserMessageActions({
    super.key,
    required this.onCopy,
    required this.onEdit,
  });

  final VoidCallback onCopy;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Align(
      alignment: Alignment.centerRight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.ltr,
        children: [
          IconButton(
            key: const ValueKey('user-message-copy'),
            tooltip: l10n.copyMessage,
            visualDensity: VisualDensity.compact,
            iconSize: 17,
            color: muted,
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded),
          ),
          IconButton(
            key: const ValueKey('user-message-edit'),
            tooltip: l10n.editMessage,
            visualDensity: VisualDensity.compact,
            iconSize: 17,
            color: muted,
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
    );
  }
}

/// The small row under a reply: copy, read aloud, 👍 👎 and ask again.
class ReplyActions extends StatelessWidget {
  const ReplyActions({
    super.key,
    required this.index,
    required this.onCopy,
    required this.speaking,
    required this.onSpeak,
    this.rating,
    this.onRate,
    this.onAskAgain,
    this.onShare,
    this.onReport,
  });

  final int index;
  final VoidCallback onCopy;
  final bool speaking;
  final VoidCallback onSpeak;
  final String? rating;
  final ValueChanged<String>? onRate;
  final VoidCallback? onAskAgain;
  final VoidCallback? onShare;

  /// «بلّغ» (App Store 1.2): sends this reply or picture to the owner's review.
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget action(
      String key,
      IconData icon,
      String tooltip,
      VoidCallback? onPressed, {
      Color? color,
    }) => IconButton(
      key: ValueKey('$key-$index'),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      color: color ?? muted,
      onPressed: onPressed,
      icon: Icon(icon),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(
        textDirection: TextDirection.ltr,
        children: [
          action('reply-copy', Icons.copy_rounded, l10n.copyReply, onCopy),
          action(
            'reply-speak',
            speaking ? Icons.stop_circle_outlined : Icons.volume_up_rounded,
            speaking ? l10n.stopReading : l10n.readAloud,
            onSpeak,
            color: speaking ? ChatFlexColors.orange : null,
          ),
          if (onRate != null) ...[
            action(
              'reply-up',
              rating == 'up'
                  ? Icons.thumb_up_alt_rounded
                  : Icons.thumb_up_alt_outlined,
              l10n.goodReply,
              () => onRate!(rating == 'up' ? 'none' : 'up'),
              color: rating == 'up' ? ChatFlexColors.orange : null,
            ),
            action(
              'reply-down',
              rating == 'down'
                  ? Icons.thumb_down_alt_rounded
                  : Icons.thumb_down_alt_outlined,
              l10n.badReply,
              () => onRate!(rating == 'down' ? 'none' : 'down'),
              color: rating == 'down' ? ChatFlexColors.orange : null,
            ),
          ],
          if (onShare != null)
            action(
              'reply-share',
              Icons.ios_share_rounded,
              l10n.shareReply,
              onShare,
            ),
          if (onAskAgain != null)
            action(
              'reply-again',
              Icons.refresh_rounded,
              l10n.askAgain,
              onAskAgain,
            ),
          if (onReport != null)
            action(
              'reply-report',
              Icons.outlined_flag_rounded,
              arabic ? 'بلّغ' : 'Report',
              onReport,
            ),
        ],
      ),
    );
  }
}

/// Text whose links can be tapped: `[title](https://…)` shows only the title
/// (web search sources), and bare https links show as they are.
class LinkText extends StatefulWidget {
  const LinkText(this.text, {super.key, this.style, this.open});

  final String text;
  final TextStyle? style;

  /// Replaced in tests; opens the link in the in-app browser by default.
  final void Function(Uri url)? open;

  static final _pattern = RegExp(
    r'\[([^\]\n]{1,120})\]\((https://[^\s)]+)\)|https://[^\s)\]]+',
  );

  @override
  State<LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<LinkText> {
  final _taps = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final tap in _taps) {
      tap.dispose();
    }
    super.dispose();
  }

  void _open(Uri url) {
    final open = widget.open;
    if (open != null) {
      open(url);
    } else {
      launchUrl(url, mode: LaunchMode.inAppBrowserView);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    if (!text.contains('https://')) return Text(text, style: widget.style);
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
    final spans = <InlineSpan>[];
    var last = 0;
    for (final match in LinkText._pattern.allMatches(text)) {
      if (match.start > last) {
        spans.add(TextSpan(text: text.substring(last, match.start)));
      }
      final link = match.group(2) ?? match.group(0)!;
      final url = Uri.tryParse(link);
      final label = match.group(1) ?? link;
      if (url == null) {
        spans.add(TextSpan(text: match.group(0)));
      } else {
        final tap = TapGestureRecognizer()..onTap = () => _open(url);
        _taps.add(tap);
        spans.add(
          TextSpan(
            text: label,
            recognizer: tap,
            style: const TextStyle(
              color: ChatFlexColors.orange,
              decoration: TextDecoration.underline,
              decorationColor: ChatFlexColors.orange,
            ),
          ),
        );
      }
      last = match.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return Text.rich(TextSpan(children: spans), style: widget.style);
  }
}

/// «ورّيني»: a picture in a reply, with the octopus beside it reaching an arm
/// toward it and looking at it. Tap to see it full screen.
class ShownPicture extends StatelessWidget {
  const ShownPicture({super.key, required this.title, required this.url});

  final String title;
  final Uri url;

  void _open(BuildContext context) => openPicture(context, title, url);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final actions = isDrawnPicture(url)
        ? PictureActionsScope.maybeOf(context)
        : null;
    final picture = Padding(
      key: const ValueKey('shown-picture'),
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          const OctopusCharacter(
            mood: OctopusMood.speaking,
            size: 64,
            pointAt: Offset(1, -.35),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: GestureDetector(
              onTap: () => _open(context),
              onLongPress: () => showPictureMenu(context, url),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: Stack(
                    alignment: Alignment.bottomLeft,
                    children: [
                      Image.network(
                        url.toString(),
                        fit: BoxFit.cover,
                        // A square of the right size until the first bytes
                        // arrive, so the bubble doesn't jump.
                        frameBuilder: (context, child, frame, sync) =>
                            sync || frame != null
                            ? child
                            : Container(
                                width: 240,
                                height: 240,
                                color: scheme.surfaceContainerHighest,
                              ),
                        loadingBuilder: (context, child, progress) =>
                            progress == null
                            ? child
                            : Container(
                                width: 240,
                                height: 240,
                                color: scheme.surfaceContainerHighest,
                                alignment: Alignment.center,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  value: progress.expectedTotalBytes == null
                                      ? null
                                      : progress.cumulativeBytesLoaded /
                                            progress.expectedTotalBytes!,
                                ),
                              ),
                        errorBuilder: (context, error, stack) => Container(
                          height: 120,
                          color: scheme.surfaceContainerHighest,
                          alignment: Alignment.center,
                          child: const Icon(Icons.image_not_supported_outlined),
                        ),
                      ),
                      if (title.isNotEmpty && title != 'صورة من ChatFlex')
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Colors.black54],
                            ),
                          ),
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (actions == null) return picture;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        picture,
        Padding(
          padding: const EdgeInsets.only(top: 8, left: 68),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final action in PictureAction.values)
                ActionChip(
                  key: ValueKey('picture-${action.name}'),
                  avatar: Text(action.emoji),
                  label: Text(action.label),
                  labelStyle: const TextStyle(fontSize: 12.5),
                  visualDensity: VisualDensity.compact,
                  shape: const StadiumBorder(),
                  side: BorderSide(
                    color: scheme.onSurface.withValues(alpha: .12),
                  ),
                  backgroundColor: scheme.surfaceContainerHighest.withValues(
                    alpha: .5,
                  ),
                  onPressed: () => actions.onAction(url, action),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Three dots that rise and fade in turn, like a chat app's "is typing".
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    return SizedBox(
      key: const ValueKey('typing-dots'),
      height: 22,
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          children: [
            for (var i = 0; i < 3; i++)
              _dot(color, (_clock.value - i * .18) % 1.0),
          ],
        ),
      ),
    );
  }

  Widget _dot(Color color, double t) {
    // A short hop in the first part of each cycle, then rest.
    final hop = t < .5 ? math.sin(t / .5 * math.pi) : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Transform.translate(
        offset: Offset(0, -5 * hop),
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .35 + .55 * hop),
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

/// A small emoji badge that pops onto the customer's bubble.
class _Reaction extends StatelessWidget {
  const _Reaction(this.emoji);

  final String emoji;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      key: ValueKey('reaction-$emoji'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: Curves.elasticOut,
      builder: (context, value, child) =>
          Transform.scale(scale: value, child: child),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.surface, width: 2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x22000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Text(emoji, style: const TextStyle(fontSize: 15)),
      ),
    );
  }
}

/// «تفكير عميق»: the model's thinking as steps. While it thinks it is open
/// and follows the newest step; afterwards it folds to «فكّر 12 ثانية ▾».
class ThinkingPanel extends StatefulWidget {
  const ThinkingPanel({
    super.key,
    required this.thoughts,
    this.seconds,
    this.live = false,
  });

  final String thoughts;
  final int? seconds;
  final bool live;

  /// The thinking cut into short steps (paragraphs or lines).
  static List<String> steps(String thoughts) => [
    for (final part in thoughts.split(RegExp(r'\n\s*\n|\n')))
      if (part.trim().isNotEmpty) part.trim().replaceAll('**', ''),
  ];

  @override
  State<ThinkingPanel> createState() => _ThinkingPanelState();
}

class _ThinkingPanelState extends State<ThinkingPanel>
    with SingleTickerProviderStateMixin {
  bool _open = false;
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.live) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(ThinkingPanel old) {
    super.didUpdateWidget(old);
    if (widget.live && !_pulse.isAnimating) _pulse.repeat(reverse: true);
    if (!widget.live && _pulse.isAnimating) _pulse.stop();
    if (widget.live) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final steps = ThinkingPanel.steps(widget.thoughts);
    final open = widget.live || _open;
    final muted = scheme.onSurfaceVariant;
    final title = widget.live
        ? l10n.thinkingLive
        : widget.seconds == null
        ? l10n.thoughtSteps
        : l10n.thoughtFor(widget.seconds!);
    return Padding(
      key: const ValueKey('thinking-panel'),
      padding: EdgeInsets.only(bottom: widget.live ? 0 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            key: const ValueKey('thinking-toggle'),
            borderRadius: BorderRadius.circular(10),
            onTap: widget.live ? null : () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FadeTransition(
                    opacity: Tween(begin: .45, end: 1.0).animate(_pulse),
                    child: const Icon(
                      Icons.psychology_rounded,
                      size: 18,
                      color: ChatFlexColors.orange,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: muted,
                    ),
                  ),
                  if (!widget.live)
                    Icon(
                      open
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: muted,
                    ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !open
                ? const SizedBox(width: double.infinity)
                : Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsetsDirectional.only(start: 10),
                    decoration: BoxDecoration(
                      border: BorderDirectional(
                        start: BorderSide(
                          color: ChatFlexColors.orange.withValues(alpha: .45),
                          width: 2,
                        ),
                      ),
                    ),
                    constraints: BoxConstraints(
                      maxHeight: widget.live ? 150 : 320,
                    ),
                    child: ListView.builder(
                      controller: _scroll,
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: steps.length,
                      itemBuilder: (context, index) {
                        final newest = widget.live && index == steps.length - 1;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 300),
                            opacity: newest ? 1 : .78,
                            child: Text(
                              steps[index],
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.45,
                                color: muted,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
