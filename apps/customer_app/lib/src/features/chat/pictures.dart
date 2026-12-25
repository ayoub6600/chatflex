import 'dart:ui' as ui;

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import 'message_bubble.dart';
import 'picture_save.dart';
import 'picture_viewer.dart';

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
    final choices =
        pictures.length > 2 &&
        isDrawnPicture(pictures.first.url) &&
        PictureActionsScope.maybeOf(context) != null;
    return Padding(
      key: const ValueKey('picture-gallery'),
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          GridView.count(
            crossAxisCount: columns,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: [
              for (final (i, p) in pictures.indexed)
                _Tile(
                  picture: p,
                  label: pictures.length > 2 ? '${i + 1}' : null,
                  onTap: () => openPictures(context, pictures, index: i),
                ),
            ],
          ),
          // Four options: pick one to make it sharper, cut it out or change it.
          if (choices)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'اضغط على اللي عجبتك 👆 تقدر تكبّرها، تفرّغها أو تعدّلها',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.picture, this.label, this.onTap});

  final ReplyPicture picture;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap ?? () => openPicture(context, picture.title, picture.url),
      onLongPress: () => showPictureMenu(context, picture.url),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: scheme.surfaceContainerHighest),
            Image.network(
              picture.url.toString(),
              fit: BoxFit.cover,
              cacheWidth: 600,
              // Fades in when it arrives instead of popping.
              frameBuilder: (context, child, frame, sync) => sync
                  ? child
                  : AnimatedOpacity(
                      opacity: frame == null ? 0 : 1,
                      duration: const Duration(milliseconds: 250),
                      child: child,
                    ),
              errorBuilder: (context, error, stack) => Icon(
                Icons.image_not_supported_outlined,
                color: scheme.onSurfaceVariant,
              ),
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
void openPicture(BuildContext context, String title, Uri url) =>
    openPictures(context, [(title: title, url: url)]);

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
  final _search = TextEditingController();
  _AlbumFilter _filter = _AlbumFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The pictures the search words and the chosen kind leave.
  List<ViewedPicture> _shown(List<Map<String, dynamic>> all) {
    final words = _search.text.trim().toLowerCase();
    return [
      for (final row in all)
        if (_filter.keeps(row) &&
            (words.isEmpty ||
                '${row['title'] ?? ''} ${row['prompt'] ?? ''} ${row['text'] ?? ''}'
                    .toLowerCase()
                    .contains(words)))
          if (Uri.tryParse('${row['url']}') case final url?)
            (
              title: '${row['title'] ?? ''}'.startsWith('AD::')
                  ? ''
                  : '${row['title'] ?? ''}',
              url: url,
            ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
          final all = snapshot.data;
          if (all == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (all.isEmpty) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'مازال ما فيش صور. قول للأخطبوط «وريني…» أو «ارسملي…» 🎨'
                      .called,
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final pictures = _shown(all);
          return RefreshIndicator(
            onRefresh: () async {
              final next = widget.api.album();
              setState(() => _pictures = next);
              await next;
            },
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          key: const ValueKey('album-search'),
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: 'دوّر في صورك… (قهوة، سيارة، إعلان)',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: _search.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'امسح',
                                    icon: const Icon(Icons.close_rounded),
                                    onPressed: () =>
                                        setState(() => _search.clear()),
                                  ),
                            filled: true,
                            fillColor: scheme.surfaceContainerHighest
                                .withValues(alpha: .6),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 10,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final filter in _AlbumFilter.values)
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    end: 8,
                                  ),
                                  child: ChoiceChip(
                                    key: ValueKey('album-${filter.name}'),
                                    label: Text(
                                      '${filter.label} · ${all.where(filter.keeps).length}',
                                    ),
                                    selected: _filter == filter,
                                    selectedColor: ChatFlexColors.orange
                                        .withValues(alpha: .22),
                                    onSelected: (_) =>
                                        setState(() => _filter = filter),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (pictures.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: Text('ما لقيتش صور بهالكلام 🔍')),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                    sliver: SliverGrid.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 180,
                            mainAxisSpacing: 6,
                            crossAxisSpacing: 6,
                          ),
                      itemCount: pictures.length,
                      itemBuilder: (context, i) => _Tile(
                        picture: pictures[i],
                        onTap: () => openPictures(context, pictures, index: i),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

enum _AlbumFilter {
  all('الكل'),
  drawn('رسمتها'),
  web('من النت'),
  ads('إعلانات');

  const _AlbumFilter(this.label);

  final String label;

  bool keeps(Map<String, dynamic> row) => switch (this) {
    _AlbumFilter.all => true,
    _AlbumFilter.drawn => row['drawn'] == true && row['ad'] != true,
    _AlbumFilter.web => row['drawn'] != true,
    _AlbumFilter.ads =>
      row['ad'] == true || '${row['title'] ?? ''}'.startsWith('AD::'),
  };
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
