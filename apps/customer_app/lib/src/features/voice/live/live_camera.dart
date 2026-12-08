import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'live_frames.dart';

/// The camera during a voice chat, done the way the big assistants do it:
/// the preview keeps running and small frames are read straight from the
/// video stream (no photos, so no flash, refocus or shutter sound), about
/// one a second, with a cheap scene-change hint for idle traffic.
class LiveCameraView extends StatefulWidget {
  const LiveCameraView({
    super.key,
    required this.onFrame,
    this.onFailed,
    this.onLensChanged,
  });

  /// A small JPEG, and whether the scene changed since the last one.
  final void Function(
    Uint8List jpeg, {
    required bool changed,
    required DateTime capturedAt,
  })
  onFrame;
  final VoidCallback? onLensChanged;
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
  int _generation = 0;
  int _failedFrames = 0;

  /// About one frame a second, like ChatGPT and Gemini Live.
  static const _every = Duration(milliseconds: 1000);

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final generation = ++_generation;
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
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: defaultTargetPlatform == TargetPlatform.iOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.yuv420,
      );
      await controller.initialize();
      if (!mounted || generation != _generation) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
      _lastPrint = null;
      _failedFrames = 0;
      _last = DateTime.fromMillisecondsSinceEpoch(0);
      await controller.startImageStream((image) {
        if (mounted && generation == _generation) _onImage(image, generation);
      });
    } catch (_) {
      if (mounted && generation == _generation) widget.onFailed?.call();
    }
  }

  void _onImage(CameraImage image, int generation) {
    final now = DateTime.now();
    if (_busy || now.difference(_last) < _every) return;
    _busy = true;
    _last = now;
    // The camera reuses its buffers: copy now, shrink off the UI thread.
    final bgra = image.format.group == ImageFormatGroup.bgra8888;
    final frame = RawFrame(
      width: image.width,
      height: image.height,
      planes: [for (final p in image.planes) Uint8List.fromList(p.bytes)],
      rowStrides: [for (final p in image.planes) p.bytesPerRow],
      pixelStrides: [for (final p in image.planes) p.bytesPerPixel ?? 1],
      bgra: bgra,
      rotation: _cameras[_index].sensorOrientation,
    );
    unawaited(_shrink(frame, generation: generation, capturedAt: now));
  }

  Future<void> _shrink(
    RawFrame frame, {
    required int generation,
    required DateTime capturedAt,
  }) async {
    try {
      final shrunk = await compute(shrinkFrame, frame);
      if (!mounted || generation != _generation) return;
      final changed =
          frameChange(_lastPrint, shrunk.print) >= liveFrameChangeThreshold;
      if (changed) _lastPrint = shrunk.print;
      _failedFrames = 0;
      widget.onFrame(shrunk.jpeg, changed: changed, capturedAt: capturedAt);
    } catch (_) {
      if (mounted && generation == _generation && ++_failedFrames == 3) {
        widget.onFailed?.call();
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _flip() async {
    if (_cameras.length < 2) return;
    ++_generation;
    widget.onLensChanged?.call();
    final old = _controller;
    setState(() => _controller = null);
    try {
      await old?.stopImageStream();
    } catch (_) {}
    await old?.dispose();
    _index = (_index + 1) % _cameras.length;
    await _open();
  }

  @override
  void dispose() {
    ++_generation;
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
              FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: controller.value.previewSize?.height ?? 300,
                  height: controller.value.previewSize?.width ?? 400,
                  child: CameraPreview(controller),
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
