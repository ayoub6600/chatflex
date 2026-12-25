import 'dart:async';
import 'dart:ui' as ui;

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

/// A photo ready to go with the next message.
typedef PickedPhoto = ({Uint8List bytes, String name});

/// Copied pictures on their way to the message box.
///
/// iOS: Flutter ignores a pasted picture, so ios/Runner/AppDelegate.swift
/// (`ImagePaste`) catches the paste and reports it here, but only while the
/// chat's message box is [setActive]. Android: the keyboard hands the picture
/// straight to the text field, and [read] serves the long-press menu.
///
/// An installed build without the native side simply never reports a picture.
class ImagePaste {
  ImagePaste({MethodChannel? channel, bool? supported})
    : _channel = channel ?? const MethodChannel('chatflex/image_paste'),
      _supported =
          supported ??
          (!kIsWeb &&
              (defaultTargetPlatform == TargetPlatform.iOS ||
                  defaultTargetPlatform == TargetPlatform.android));

  final MethodChannel _channel;
  final bool _supported;

  /// Whether a picture is waiting in the clipboard, as of the last [refresh].
  final available = ValueNotifier(false);

  /// [onPaste] gets a future as soon as the paste starts, so the box can show
  /// that the picture is coming.
  void listen(void Function(Future<Uint8List?> picture) onPaste) {
    if (!_supported) return;
    Completer<Uint8List?>? coming;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'pasting':
          if (coming?.isCompleted == false) coming!.complete(null);
          coming = Completer<Uint8List?>();
          onPaste(coming!.future);
        case 'pasted':
          if (coming?.isCompleted == false) {
            coming!.complete(call.arguments as Uint8List?);
          }
      }
    });
  }

  bool _disposed = false;

  void dispose() {
    _disposed = true;
    if (_supported) _channel.setMethodCallHandler(null);
    available.dispose();
  }

  /// Whether the message box has the focus: other text fields paste as usual.
  Future<void> setActive(bool active) => _call<void>('setActive', active);

  Future<void> refresh() async {
    final has = await _call<bool>('hasImage') ?? false;
    if (!_disposed) available.value = has;
  }

  Future<Uint8List?> read() => _call<Uint8List>('read');

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    if (!_supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

const _maxSide = 1600;

/// Shrinks a pasted picture to what the server needs (at most 1600 px, JPEG).
/// Screenshots arrive as PNGs of several megabytes. The phone's own decoder
/// does the heavy part, and the encoding stays off the UI thread.
Future<Uint8List> shrinkPastedImage(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final longest = width > height ? width : height;
      if (longest <= _maxSide) return const ui.TargetImageSize();
      return width >= height
          ? const ui.TargetImageSize(width: _maxSide)
          : const ui.TargetImageSize(height: _maxSide);
    },
  );
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final data = await image.toByteData();
      if (data == null) throw StateError('undecodable');
      return await compute(_encodeJpeg, (
        rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        width: image.width,
        height: image.height,
      ));
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

Uint8List _encodeJpeg(({Uint8List rgba, int width, int height}) raw) {
  // JPEG has no transparency: see-through parts turn white, not black. The
  // colours are already multiplied by their alpha.
  final rgba = Uint8List.fromList(raw.rgba);
  for (var i = 0; i < rgba.length; i += 4) {
    final rest = 255 - rgba[i + 3];
    if (rest == 0) continue;
    for (var c = i; c < i + 3; c++) {
      final value = rgba[c] + rest;
      rgba[c] = value > 255 ? 255 : value;
    }
    rgba[i + 3] = 255;
  }
  return img.encodeJpg(
    img.Image.fromBytes(
      width: raw.width,
      height: raw.height,
      bytes: rgba.buffer,
      numChannels: 4,
    ),
    quality: 82,
  );
}

/// The small picture inside the message box: a soft sheen while it loads,
/// then the picture settles in, with a small × on its corner.
class ComposerPhoto extends StatelessWidget {
  const ComposerPhoto({
    super.key,
    required this.bytes,
    required this.onRemove,
    required this.removeTooltip,
    required this.loadingLabel,
  });

  /// Null while the picture is still loading.
  final Uint8List? bytes;
  final VoidCallback onRemove;
  final String removeTooltip;
  final String loadingLabel;

  static const _side = 72.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bytes = this.bytes;
    return SizedBox(
      width: _side + 16,
      height: _side + 16,
      child: Stack(
        children: [
          PositionedDirectional(
            start: 0,
            bottom: 0,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
              ),
              // A hairline, so a white screenshot still has an edge.
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: SizedBox.square(
                dimension: _side,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  switchInCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween(begin: .9, end: 1.0).animate(animation),
                      child: child,
                    ),
                  ),
                  child: bytes == null
                      ? _Sheen(
                          key: const ValueKey('photo-loading'),
                          label: loadingLabel,
                        )
                      : Image.memory(
                          bytes,
                          key: ObjectKey(bytes),
                          width: _side,
                          height: _side,
                          fit: BoxFit.cover,
                          // The box shows a stamp-sized picture: decode it small.
                          cacheWidth:
                              (_side *
                                      2 *
                                      MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                          gaplessPlayback: true,
                        ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            end: 0,
            top: 0,
            child: Tooltip(
              message: removeTooltip,
              child: Semantics(
                button: true,
                child: GestureDetector(
                  key: const ValueKey('photo-remove'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onRemove,
                  child: SizedBox.square(
                    dimension: 36,
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.inverseSurface,
                          border: Border.all(color: scheme.surface, width: 2),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: scheme.onInverseSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Sheen extends StatefulWidget {
  const _Sheen({super.key, required this.label});
  final String label;

  @override
  State<_Sheen> createState() => _SheenState();
}

class _SheenState extends State<_Sheen> with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sweep.stop();
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    liveRegion: true,
    child: AnimatedBuilder(
      animation: _sweep,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(-3 + 4 * _sweep.value, -1),
            end: Alignment(-1 + 4 * _sweep.value, 1),
            colors: [
              ChatFlexColors.orange.withValues(alpha: .12),
              ChatFlexColors.orange.withValues(alpha: .38),
              ChatFlexColors.orange.withValues(alpha: .12),
            ],
          ),
        ),
        child: child,
      ),
      child: const Center(
        child: Icon(Icons.image_outlined, color: ChatFlexColors.orange),
      ),
    ),
  );
}
