import 'dart:ui' as ui;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import 'pictures.dart';

/// How a reply leaves the app; replaced in tests.
typedef ShareSender = Future<void> Function({
  String? text,
  List<XFile>? files,
  Rect? origin,
});

Future<void> _systemShare({String? text, List<XFile>? files, Rect? origin}) =>
    SharePlus.instance.share(
      ShareParams(text: text, files: files, sharePositionOrigin: origin),
    );

/// `[[DREW:…]]` notes (the English drawing prompt) and other notes for the
/// octopus: never part of what is shared.
final _notes = RegExp(r'\n*\[\[[A-Z0-9]+:[^\n]*?\]\]');

/// `![title](https://…)`: a picture in the reply.
final _picture = RegExp(r'\n*!\[([^\]\n]{0,300})\]\((https://[^\s)]+)\)');

/// The reply as a person reads it: no notes, no picture links.
String shareableText(String answer) =>
    answer.replaceAll(_notes, '').replaceAll(_picture, '').trim();

/// The pictures in a reply, in order.
List<Uri> sharedPictures(String answer) => [
  for (final m in _picture.allMatches(answer)) ?Uri.tryParse(m.group(2)!),
];

/// A preview of the branded card with "share as picture" and "share as text".
/// A reply with a drawing shares the drawing itself, full size.
Future<void> showShareReply(
  BuildContext context, {
  required String question,
  required String answer,
  ShareSender? send,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  constraints: BoxConstraints(
    maxHeight: MediaQuery.sizeOf(context).height * .9,
  ),
  backgroundColor: Colors.transparent,
  builder: (_) => GlassSheet(
    child: _ShareReplySheet(
      question: question,
      answer: answer,
      send: send ?? _systemShare,
    ),
  ),
);

class _ShareReplySheet extends StatefulWidget {
  const _ShareReplySheet({
    required this.question,
    required this.answer,
    required this.send,
  });

  final String question;
  final String answer;
  final ShareSender send;

  @override
  State<_ShareReplySheet> createState() => _ShareReplySheetState();
}

class _ShareReplySheetState extends State<_ShareReplySheet> {
  final _card = GlobalKey();
  bool _working = false;

  Rect? _origin() {
    final box = context.findRenderObject() as RenderBox?;
    return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  late final String _clean = shareableText(widget.answer);
  late final List<Uri> _pictures = sharedPictures(widget.answer);

  String get _text => _clean.isEmpty
      ? '— ${context.l10n.sharedFromChatFlex} 🐙'
      : '$_clean\n\n— ${context.l10n.sharedFromChatFlex} 🐙';

  Future<void> _drawing() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final files = [for (final url in _pictures) await pictureFile(url)];
      await widget.send(files: files, origin: _origin());
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l10n.requestFailed)));
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _asText() async {
    await widget.send(text: _text, origin: _origin());
    if (mounted) Navigator.pop(context);
  }

  Future<void> _asPicture() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final boundary =
          _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) throw StateError('no picture');
      await widget.send(
        files: [
          XFile.fromData(
            bytes.buffer.asUint8List(),
            mimeType: 'image/png',
            name: 'chatflex.png',
          ),
        ],
        origin: _origin(),
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l10n.requestFailed)));
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_pictures.isNotEmpty) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: Image.network(
                    _pictures.first.toString(),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('share-drawing'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
                onPressed: _working ? null : _drawing,
                icon: const Icon(Icons.photo_outlined),
                label: Text(
                  _pictures.length > 1 ? 'شارك الصور' : 'شارك الصورة',
                ),
              ),
              if (_clean.isNotEmpty) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('share-text'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: _working ? null : _asText,
                  icon: const Icon(Icons.notes_rounded),
                  label: Text(l10n.shareAsText),
                ),
              ],
            ] else ...[
              RepaintBoundary(
                key: _card,
                child: ShareCard(question: widget.question, answer: _clean),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('share-image'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
                onPressed: _working ? null : _asPicture,
                icon: const Icon(Icons.image_outlined),
                label: Text(l10n.shareAsImage),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('share-text'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _working ? null : _asText,
                icon: const Icon(Icons.notes_rounded),
                label: Text(l10n.shareAsText),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The picture that gets shared: the question, the octopus's answer and the
/// ChatFlex name, on the brand colours.
class ShareCard extends StatelessWidget {
  const ShareCard({super.key, required this.question, required this.answer});

  final String question;
  final String answer;

  static const _maxAnswer = 900;

  @override
  Widget build(BuildContext context) {
    final shown = answer.length > _maxAnswer
        ? '${answer.substring(0, _maxAnswer)}…'
        : answer;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ChatFlexColors.carbon, Color(0xFF2A1A10)],
        ),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white, height: 1.55),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (question.trim().isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: ChatFlexColors.orange.withValues(alpha: .25),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(question, maxLines: 4),
                ),
              ),
            const SizedBox(height: 12),
            Row(
              textDirection: TextDirection.ltr,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ChatFlexMark(size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(shown),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              textDirection: TextDirection.ltr,
              children: [
                Text(
                  'ChatFlex',
                  style: TextStyle(
                    color: ChatFlexColors.orange,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                const Spacer(),
                Text(
                  'chatflex.aljidartech.com',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .6),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
