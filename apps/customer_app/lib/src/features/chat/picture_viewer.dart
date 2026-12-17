import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'picture_save.dart';

/// A button under one of our drawn pictures: «حسّن الدقة» (hd), «فرّغ
/// الخلفية» (bg), «4 اختيارات ثانية» (more) or «عدّلها» (edit).
enum PictureAction {
  hd('✨', 'دقة أعلى'),
  more('🎨', '4 اختيارات'),
  bg('✂️', 'فرّغ الخلفية'),
  edit('✏️', 'عدّلها');

  const PictureAction(this.emoji, this.label);

  final String emoji;
  final String label;
}

/// The chat tells the pictures inside it what their buttons do. Pictures
/// outside a chat (the album, a test) simply show no buttons.
class PictureActionsScope extends InheritedWidget {
  const PictureActionsScope({
    super.key,
    required this.onAction,
    required super.child,
  });

  final void Function(Uri url, PictureAction action) onAction;

  static PictureActionsScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PictureActionsScope>();

  @override
  bool updateShouldNotify(PictureActionsScope oldWidget) =>
      oldWidget.onAction != onAction;
}

/// A picture ChatFlex drew itself (not one found on the web): only these can
/// be made sharper, cut out or redrawn.
bool isDrawnPicture(Uri url) =>
    url.path.contains('/api/v1/pictures/') &&
    RegExp(r'^[a-z0-9]{40}\.(jpg|png|webp)$')
        .hasMatch(url.pathSegments.isEmpty ? '' : url.pathSegments.last);

/// One picture for the viewer.
typedef ViewedPicture = ({String title, Uri url});

/// Opens [pictures] full screen at [index]: swipe between them, pinch or
/// double-tap to zoom, drag down to close.
void openPictures(
  BuildContext context,
  List<ViewedPicture> pictures, {
  int index = 0,
}) {
  if (pictures.isEmpty) return;
  final actions = PictureActionsScope.maybeOf(context);
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (context, animation, secondary) => FadeTransition(
        opacity: animation,
        child: PictureViewer(
          pictures: pictures,
          initial: index.clamp(0, pictures.length - 1),
          onAction: actions?.onAction,
        ),
      ),
    ),
  );
}

class PictureViewer extends StatefulWidget {
  const PictureViewer({
    super.key,
    required this.pictures,
    this.initial = 0,
    this.onAction,
  });

  final List<ViewedPicture> pictures;
  final int initial;
  final void Function(Uri url, PictureAction action)? onAction;

  @override
  State<PictureViewer> createState() => _PictureViewerState();
}

class _PictureViewerState extends State<PictureViewer>
    with SingleTickerProviderStateMixin {
  late final _pages = PageController(initialPage: widget.initial);
  final _zoom = TransformationController();
  late final _zoomAnimation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(_animateZoom);
  Animation<Matrix4>? _zoomTween;
  late int _index = widget.initial;
  Offset _tapAt = Offset.zero;
  double _drag = 0;
  bool _zoomed = false;
  bool _chrome = true;
  bool _mark = false;

  ViewedPicture get _current => widget.pictures[_index];

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
      if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
    });
  }

  void _animateZoom() {
    final tween = _zoomTween;
    if (tween != null) _zoom.value = tween.value;
  }

  /// Double tap: zoom into where the finger was, or back out.
  void _toggleZoom() {
    final end = _zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(-_tapAt.dx * 1.5, -_tapAt.dy * 1.5, 0, 1)
            ..scaleByDouble(2.5, 2.5, 1, 1));
    _zoomTween = Matrix4Tween(begin: _zoom.value, end: end).animate(
      CurvedAnimation(parent: _zoomAnimation, curve: Curves.easeOutCubic),
    );
    _zoomAnimation.forward(from: 0);
  }

  void _dragEnd(DragEndDetails details) {
    if (_drag.abs() > 120 || (details.primaryVelocity ?? 0).abs() > 900) {
      Navigator.of(context).maybePop();
    } else {
      setState(() => _drag = 0);
    }
  }

  void _act(PictureAction action) {
    final onAction = widget.onAction;
    if (onAction == null) return;
    HapticFeedback.selectionClick();
    final url = _current.url;
    Navigator.of(context).pop();
    onAction(url, action);
  }

  @override
  void dispose() {
    _pages.dispose();
    _zoom.dispose();
    _zoomAnimation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.pictures.length;
    final title = _current.title.startsWith('AD::') ? '' : _current.title;
    final drawn = isDrawnPicture(_current.url) && widget.onAction != null;
    final fade = (1 - _drag.abs() / 320).clamp(0.0, 1.0);
    return Scaffold(
      key: const ValueKey('picture-viewer'),
      backgroundColor: Colors.black.withValues(alpha: fade),
      body: Stack(
        children: [
          GestureDetector(
            onTap: () => setState(() => _chrome = !_chrome),
            onDoubleTapDown: (details) => _tapAt = details.localPosition,
            onDoubleTap: _toggleZoom,
            onVerticalDragUpdate: _zoomed
                ? null
                : (details) => setState(() => _drag += details.delta.dy),
            onVerticalDragEnd: _zoomed ? null : _dragEnd,
            child: Transform.translate(
              offset: Offset(0, _drag),
              child: PageView.builder(
                controller: _pages,
                physics: _zoomed
                    ? const NeverScrollableScrollPhysics()
                    : const PageScrollPhysics(),
                itemCount: count,
                onPageChanged: (index) => setState(() {
                  _index = index;
                  _zoom.value = Matrix4.identity();
                }),
                itemBuilder: (context, index) => InteractiveViewer(
                  transformationController: index == _index ? _zoom : null,
                  minScale: 1,
                  maxScale: 5,
                  panEnabled: _zoomed,
                  child: Center(
                    child: Image.network(
                      widget.pictures[index].url.toString(),
                      fit: BoxFit.contain,
                      loadingBuilder: (context, child, progress) =>
                          progress == null
                          ? child
                          : const CircularProgressIndicator(
                              color: Colors.white70,
                              strokeWidth: 2,
                            ),
                      errorBuilder: (context, error, stack) => const Icon(
                        Icons.image_not_supported_outlined,
                        color: Colors.white54,
                        size: 48,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          AnimatedOpacity(
            opacity: _chrome && _drag == 0 ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            child: IgnorePointer(
              ignoring: !_chrome,
              child: Column(
                children: [
                  _TopBar(
                    title: title,
                    counter: count > 1 ? '${_index + 1} / $count' : null,
                    mark: _mark,
                    onMark: () => setState(() => _mark = !_mark),
                  ),
                  const Spacer(),
                  _BottomBar(
                    children: [
                      Builder(
                        builder: (button) => _ViewerButton(
                          key: const ValueKey('picture-viewer-save'),
                          icon: Icons.download_rounded,
                          label: 'احفظ',
                          onTap: () => PictureSaver.instance.save(
                            button,
                            _current.url,
                            mark: _mark,
                          ),
                        ),
                      ),
                      Builder(
                        builder: (button) => _ViewerButton(
                          key: const ValueKey('picture-viewer-share'),
                          icon: Icons.ios_share_rounded,
                          label: 'شارك',
                          onTap: () => PictureSaver.instance.share(button, [
                            _current.url,
                          ], mark: _mark),
                        ),
                      ),
                      if (drawn)
                        for (final action in PictureAction.values)
                          _ViewerButton(
                            key: ValueKey('picture-viewer-${action.name}'),
                            emoji: action.emoji,
                            label: action.label,
                            onTap: () => _act(action),
                          ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.counter,
    required this.mark,
    required this.onMark,
  });

  final String title;
  final String? counter;
  final bool mark;
  final VoidCallback onMark;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 16),
          child: Row(
            children: [
              IconButton(
                key: const ValueKey('picture-viewer-close'),
                tooltip: 'سكّر',
                color: Colors.white,
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (counter != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Text(
                    counter!,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              // A small «ChatFlex» mark in the corner of saved and shared
              // pictures, only when the customer wants it.
              FilterChip(
                key: const ValueKey('picture-viewer-mark'),
                label: const Text('علامة 🐙'),
                selected: mark,
                showCheckmark: false,
                labelStyle: TextStyle(
                  color: mark ? Colors.white : Colors.white70,
                  fontSize: 12,
                ),
                selectedColor: ChatFlexColors.orange,
                backgroundColor: Colors.white10,
                side: BorderSide(color: Colors.white.withValues(alpha: .2)),
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onMark(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 28, 8, 10),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      ),
    );
  }
}

class _ViewerButton extends StatelessWidget {
  const _ViewerButton({
    super.key,
    this.icon,
    this.emoji,
    required this.label,
    required this.onTap,
  });

  final IconData? icon;
  final String? emoji;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: SizedBox(
        width: 74,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null)
                Icon(icon, color: Colors.white, size: 24)
              else
                Text(emoji ?? '', style: const TextStyle(fontSize: 20)),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
