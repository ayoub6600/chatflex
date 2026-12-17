import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'live_frames.dart';

/// Lets the call screen ask the camera for one sharp frame («اقرالي»).
class LiveCameraController {
  /// Set while a camera view is open; true once a sharp frame is on its way.
  bool Function()? _sharp;

  /// The next frame goes out at [liveSharpFrameMaxSide] and counts as new.
  bool requestSharp() => _sharp?.call() ?? false;
}

/// The camera during a voice chat, done the way the big assistants do it:
/// the preview keeps running and small frames are read straight from the
/// video stream (no photos, so no flash, refocus or shutter sound), about
/// one a second, and only frames where the scene changed are handed on.
class LiveCameraView extends StatefulWidget {
  const LiveCameraView({
    super.key,
    required this.onFrame,
    this.onFailed,
    this.controller,
  });

  final LiveCameraController? controller;

  /// A small JPEG, and whether the scene changed since the last one.
  final void Function(Uint8List jpeg, {required bool changed}) onFrame;
  final VoidCallback? onFailed;

  @override
  State<LiveCameraView> createState() => _LiveCameraViewState();
}

class _LiveCameraViewState extends State<LiveCameraView> {
  CameraController? _controller;
  bool _busy = false;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  Uint8List? _lastPrint;
  List<CameraDescription> _cameras = const [];
  int _index = 0;
  bool _torch = false;
  bool _wantSharp = false;
  double _zoom = 1, _minZoom = 1, _maxZoom = 1, _zoomStart = 1;
  Offset? _focus;

  /// About one frame a second, like ChatGPT and Gemini Live.
  static const _every = Duration(milliseconds: 1000);

  @override
  void initState() {
    super.initState();
    widget.controller?._sharp = _requestSharp;
    unawaited(_open());
  }

  bool _requestSharp() {
    if (_controller == null) return false;
    _wantSharp = true;
    // Don't wait out the one-second gap: the person is waiting.
    _last = DateTime.fromMillisecondsSinceEpoch(0);
    return true;
  }

  Future<void> _open() async {
    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
        final back = _cameras.indexWhere(
          (camera) => camera.lensDirection == CameraLensDirection.back,
        );
        _index = back < 0 ? 0 : back;
      }
      if (_cameras.isEmpty) throw StateError('no camera');
      final controller = CameraController(
        _cameras[_index],
        // 720p: the frames stay small, but «اقرالي» needs real detail.
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: defaultTargetPlatform == TargetPlatform.iOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.yuv420,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      try {
        _minZoom = await controller.getMinZoomLevel();
        _maxZoom = math.min(await controller.getMaxZoomLevel(), 8);
      } catch (_) {
        _minZoom = _maxZoom = 1;
      }
      _zoom = _minZoom;
      _torch = false;
      setState(() => _controller = controller);
      _lastPrint = null;
      await controller.startImageStream(_onImage);
    } catch (_) {
      widget.onFailed?.call();
    }
  }

  void _onImage(CameraImage image) {
    final now = DateTime.now();
    if (_busy || now.difference(_last) < _every) return;
    _busy = true;
    _last = now;
    // The camera reuses its buffers: copy now, shrink off the UI thread.
    final bgra = image.format.group == ImageFormatGroup.bgra8888;
    final sharp = _wantSharp;
    _wantSharp = false;
    final frame = RawFrame(
      width: image.width,
      height: image.height,
      planes: [for (final p in image.planes) Uint8List.fromList(p.bytes)],
      rowStrides: [for (final p in image.planes) p.bytesPerRow],
      pixelStrides: [for (final p in image.planes) p.bytesPerPixel ?? 1],
      bgra: bgra,
      rotation: _cameras[_index].sensorOrientation,
      maxSide: sharp ? liveSharpFrameMaxSide : liveFrameMaxSide,
    );
    unawaited(_shrink(frame, sharp: sharp));
  }

  Future<void> _shrink(RawFrame frame, {bool sharp = false}) async {
    try {
      final shrunk = await compute(shrinkFrame, frame);
      if (!mounted) return;
      final changed =
          sharp ||
          frameChange(_lastPrint, shrunk.print) >= liveFrameChangeThreshold;
      if (changed) _lastPrint = shrunk.print;
      widget.onFrame(shrunk.jpeg, changed: changed);
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  Future<void> _flip() async {
    if (_cameras.length < 2) return;
    final old = _controller;
    setState(() => _controller = null);
    try {
      await old?.stopImageStream();
    } catch (_) {}
    await old?.dispose();
    _index = (_index + 1) % _cameras.length;
    await _open();
  }

  /// The phone's light, for reading in a dark place.
  Future<void> _toggleTorch() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      setState(() => _torch = !_torch);
    } catch (_) {}
  }

  /// Tap where to look: focus and light are taken from that spot.
  Future<void> _focusAt(TapUpDetails details, BoxConstraints box) async {
    final controller = _controller;
    if (controller == null) return;
    final point = Offset(
      (details.localPosition.dx / box.maxWidth).clamp(0.0, 1.0),
      (details.localPosition.dy / box.maxHeight).clamp(0.0, 1.0),
    );
    setState(() => _focus = details.localPosition);
    try {
      await controller.setFocusPoint(point);
      await controller.setExposurePoint(point);
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted) setState(() => _focus = null);
  }

  Future<void> _zoomTo(double value) async {
    final controller = _controller;
    if (controller == null || _maxZoom <= _minZoom) return;
    final zoom = value.clamp(_minZoom, _maxZoom);
    if ((zoom - _zoom).abs() < .02) return;
    _zoom = zoom;
    try {
      await controller.setZoomLevel(zoom);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant LiveCameraView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?._sharp = null;
      widget.controller?._sharp = _requestSharp;
    }
  }

  @override
  void dispose() {
    widget.controller?._sharp = null;
    final controller = _controller;
    _controller = null;
    unawaited(() async {
      try {
        await controller?.stopImageStream();
      } catch (_) {}
      await controller?.dispose();
    }());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return ClipRRect(
      key: const ValueKey('live-camera'),
      borderRadius: BorderRadius.circular(24),
      child: AspectRatio(
        aspectRatio: 3 / 4,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (controller == null)
              const ColoredBox(
                color: Colors.black,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else
              LayoutBuilder(
                builder: (context, box) => GestureDetector(
                  key: const ValueKey('live-camera-preview'),
                  // Tap to focus there, pinch to zoom in on small print.
                  onTapUp: (details) => _focusAt(details, box),
                  onScaleStart: (_) => _zoomStart = _zoom,
                  onScaleUpdate: (details) {
                    if (details.pointerCount > 1) {
                      unawaited(_zoomTo(_zoomStart * details.scale));
                    }
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FittedBox(
                        fit: BoxFit.cover,
                        clipBehavior: Clip.hardEdge,
                        child: SizedBox(
                          width: controller.value.previewSize?.height ?? 300,
                          height: controller.value.previewSize?.width ?? 400,
                          child: CameraPreview(controller),
                        ),
                      ),
                      if (_focus != null)
                        Positioned(
                          left: _focus!.dx - 28,
                          top: _focus!.dy - 28,
                          child: IgnorePointer(
                            child: Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (controller != null)
              Positioned(
                left: 8,
                bottom: 8,
                child: IconButton.filledTonal(
                  key: const ValueKey('live-camera-torch'),
                  onPressed: _toggleTorch,
                  isSelected: _torch,
                  icon: Icon(
                    _torch
                        ? Icons.flashlight_off_rounded
                        : Icons.flashlight_on_rounded,
                  ),
                ),
              ),
            if (_cameras.length > 1)
              Positioned(
                right: 8,
                bottom: 8,
                child: IconButton.filledTonal(
                  key: const ValueKey('live-camera-flip'),
                  onPressed: _flip,
                  icon: const Icon(Icons.cameraswitch_rounded),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
