import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// The camera during a voice chat: a small live preview, and about one
/// JPEG frame a second handed to [onFrame] for the octopus to look at.
class LiveCameraView extends StatefulWidget {
  const LiveCameraView({super.key, required this.onFrame, this.onFailed});

  final void Function(Uint8List jpeg) onFrame;
  final VoidCallback? onFailed;

  @override
  State<LiveCameraView> createState() => _LiveCameraViewState();
}

class _LiveCameraViewState extends State<LiveCameraView> {
  CameraController? _controller;
  Timer? _timer;
  bool _busy = false;
  List<CameraDescription> _cameras = const [];
  int _index = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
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
        // Small frames: enough to see, light on data and tokens.
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(milliseconds: 1200), (_) {
        unawaited(_capture());
      });
    } catch (_) {
      widget.onFailed?.call();
    }
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (_busy || controller == null || !controller.value.isInitialized) return;
    _busy = true;
    try {
      final shot = await controller.takePicture();
      final bytes = await shot.readAsBytes();
      if (mounted) widget.onFrame(bytes);
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  Future<void> _flip() async {
    if (_cameras.length < 2) return;
    _timer?.cancel();
    final old = _controller;
    setState(() => _controller = null);
    await old?.dispose();
    _index = (_index + 1) % _cameras.length;
    await _open();
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_controller?.dispose());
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
