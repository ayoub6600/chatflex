import 'dart:ui' as ui;

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import 'message_bubble.dart';
import 'picture_save.dart';

/// One picture in a reply: `![title](url)`.
typedef ReplyPicture = ({String title, Uri url});

/// Pictures under a reply: one with the octopus pointing at it, two side by
/// side (a comparison), or a 2×2 grid (four drawings to pick from). A title
/// that starts with `AD::` is a shop ad: the Arabic words go on the picture.
class PictureGallery extends StatelessWidget {
  const PictureGallery({super.key, required this.pictures});

  final List<ReplyPicture> pictures;

  @override
  Widget build(BuildContext context) {
    if (pictures.isEmpty) return const SizedBox.shrink();
    if (pictures.first.title.startsWith('AD::')) {
      return Column(
        children: [
          for (final p in pictures) AdPicture(title: p.title, url: p.url),
        ],
      );
    }
    if (pictures.length == 1) {
      return ShownPicture(title: pictures.first.title, url: pictures.first.url);
    }
    final columns = 2;
    return Padding(
      key: const ValueKey('picture-gallery'),
      padding: const EdgeInsets.only(top: 10),
      child: GridView.count(
        crossAxisCount: columns,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          for (final (i, p) in pictures.indexed)
            _Tile(picture: p, label: pictures.length > 2 ? '${i + 1}' : null),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.picture, this.label});

  final ReplyPicture picture;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () => openPicture(context, picture.title, picture.url),
      onLongPress: () => showPictureMenu(context, picture.url),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.network(
              picture.url.toString(),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) =>
                  ColoredBox(color: scheme.surfaceContainerHighest),
            ),
            if (label != null)
              PositionedDirectional(
                top: 8,
                start: 8,
                child: CircleAvatar(
                  radius: 13,
                  backgroundColor: Colors.black54,
                  child: Text(
                    label!,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
              )
            else if (picture.title.isNotEmpty)
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black54],
                    ),
                  ),
                  child: Text(
                    picture.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A picture on its own screen, to zoom in.
void openPicture(BuildContext context, String title, Uri url) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(
            title.startsWith('AD::') ? '' : title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            Builder(
              builder: (button) => IconButton(
                key: const ValueKey('picture-viewer-save'),
                tooltip: 'احفظ الصورة',
                icon: const Icon(Icons.download_rounded),
                onPressed: () => PictureSaver.instance.save(button, url),
              ),
            ),
            Builder(
              builder: (button) => IconButton(
                key: const ValueKey('picture-viewer-share'),
                tooltip: 'شارك الصورة',
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: () => PictureSaver.instance.share(button, [url]),
              ),
            ),
          ],
        ),
        body: Center(
          child: InteractiveViewer(
            child: Image.network(
              url.toString(),
              errorBuilder: (context, error, stack) =>
                  const Icon(Icons.image_not_supported_outlined),
            ),
          ),
        ),
      ),
    ),
  );
}

/// «صمملي إعلان»: the drawn background with the shop's Arabic words on it,
/// ready to share to Instagram, a story or WhatsApp as one picture.
class AdPicture extends StatefulWidget {
  const AdPicture({super.key, required this.title, required this.url});

  /// `AD::headline::line`.
  final String title;
  final Uri url;

  @override
  State<AdPicture> createState() => _AdPictureState();
}

class _AdPictureState extends State<AdPicture> {
  final _card = GlobalKey();
  bool _sharing = false;

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    final box = context.findRenderObject() as RenderBox?;
    try {
      final boundary =
          _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) throw StateError('no picture');
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes.buffer.asUint8List(),
              mimeType: 'image/png',
              name: 'chatflex-ad.png',
            ),
          ],
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l10n.requestFailed)));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final parts = widget.title.split('::');
    final headline = parts.length > 1 ? parts[1].trim() : '';
    final line = parts.length > 2 ? parts[2].trim() : '';
    return Padding(
      key: const ValueKey('ad-picture'),
      padding: const EdgeInsets.only(top: 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RepaintBoundary(
              key: _card,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Stack(
                  children: [
                    Image.network(
                      widget.url.toString(),
                      fit: BoxFit.fitWidth,
                      width: double.infinity,
                      errorBuilder: (context, error, stack) => Container(
                        height: 320,
                        color: ChatFlexColors.carbonSoft,
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [.45, 1],
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: .78),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            headline,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                              shadows: [
                                Shadow(blurRadius: 12, color: Colors.black54),
                              ],
                            ),
                          ),
                          if (line.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: ChatFlexColors.orange,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                line,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            OutlinedButton(
              onPressed: _sharing ? null : _share,
              child: const Text('شارك الإعلان'),
            ),
          ],
        ),
      ),
    );
  }
}

/// «ألبومي»: every picture the octopus showed or drew for you.
class AlbumPage extends StatefulWidget {
  const AlbumPage({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> {
  late Future<List<Map<String, dynamic>>> _pictures = widget.api.album();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ألبومي')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _pictures,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => setState(() => _pictures = widget.api.album()),
                child: Text(context.l10n.retry),
              ),
            );
          }
          final pictures = snapshot.data;
          if (pictures == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (pictures.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'مازال ما فيش صور. قول للأخطبوط «وريني…» أو «ارسملي…» 🎨',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: pictures.length,
            itemBuilder: (context, i) {
              final url = Uri.tryParse('${pictures[i]['url']}');
              if (url == null) return const SizedBox.shrink();
              final title = '${pictures[i]['title'] ?? ''}';
              return _Tile(
                picture: (
                  title: title.startsWith('AD::') ? '' : title,
                  url: url,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// This week's best snake players; the first one gets free messages.
Future<void> showSnakeBoard(
  BuildContext context,
  Future<Map<String, dynamic>> board,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (context) => FutureBuilder<Map<String, dynamic>>(
    future: board,
    builder: (context, snapshot) {
      final data = snapshot.data;
      if (data == null) {
        return SizedBox(
          height: 200,
          child: Center(
            child: snapshot.hasError
                ? Text(context.l10n.requestFailed)
                : const CircularProgressIndicator(),
          ),
        );
      }
      final top = (data['top'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      final mine = data['mine'];
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              'أبطال الدودة هالأسبوع 🏆🐍',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'الأول يوم الاثنين ياخذ ${data['prize'] ?? 0} رسالة هدية.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            for (final row in top)
              ListTile(
                dense: true,
                leading: Text(switch (row['rank']) {
                  1 => '🥇',
                  2 => '🥈',
                  3 => '🥉',
                  _ => '${row['rank']}',
                }, style: const TextStyle(fontSize: 20)),
                title: Text(
                  '${row['name']}',
                  style: row['me'] == true
                      ? const TextStyle(
                          color: ChatFlexColors.orange,
                          fontWeight: FontWeight.w700,
                        )
                      : null,
                ),
                trailing: Text('🍎 ${row['score']}'),
              ),
            if (top.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('مازال حد ما لعب هالأسبوع. كون الأول!'),
              ),
            if (mine is Map)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'ترتيبك: ${mine['rank']} · أحسن نتيجة: ${mine['score']}',
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      );
    },
  ),
);
