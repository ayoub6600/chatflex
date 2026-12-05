import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

/// Something another app shared to ChatFlex («شارك لـ ChatFlex»): text or a
/// link to put in the message box, a photo to ask about, or both.
@immutable
class SharedItem {
  const SharedItem({this.text, this.photo, this.photoName = 'shared.jpg'});

  final String? text;
  final Uint8List? photo;
  final String photoName;

  bool get isEmpty => (text == null || text!.isEmpty) && photo == null;
}

/// Where shares come from. The default is the iOS Share Extension through
/// receive_sharing_intent; tests pass their own.
abstract class ShareSource {
  Future<List<SharedMediaFile>> initial();
  Stream<List<SharedMediaFile>> changes();
  Future<void> reset();
  Future<Uint8List> read(String path);
}

class PluginShareSource implements ShareSource {
  @override
  Future<List<SharedMediaFile>> initial() =>
      ReceiveSharingIntent.instance.getInitialMedia();

  @override
  Stream<List<SharedMediaFile>> changes() =>
      ReceiveSharingIntent.instance.getMediaStream();

  @override
  Future<void> reset() async => ReceiveSharingIntent.instance.reset();

  @override
  Future<Uint8List> read(String path) =>
      File(path.startsWith('file://') ? Uri.parse(path).toFilePath() : path)
          .readAsBytes();
}

/// Turns what arrives from the share sheet into [SharedItem]s, once each,
/// and clears it so it is not handled again on the next start.
class SharedInbox {
  SharedInbox({ShareSource? source}) : _source = source ?? PluginShareSource();

  final ShareSource _source;
  StreamSubscription<List<SharedMediaFile>>? _subscription;

  /// Only the iOS app has the Share Extension.
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// The server takes JPEG, PNG and WebP up to 6 MB; anything else is
  /// redrawn as a PNG of at most 1600 px first.
  static const maxPhotoBytes = 6 * 1024 * 1024;
  static const _sent = {'jpg', 'jpeg', 'png', 'webp'};

  /// Calls [onItem] for what was shared before the app opened, then for every
  /// share while it runs. [onError] gets a photo that could not be read.
  Future<void> listen(
    void Function(SharedItem item) onItem, {
    void Function()? onError,
  }) async {
    Future<void> handle(List<SharedMediaFile> files) async {
      if (files.isEmpty) return;
      try {
        final item = await _toItem(files);
        if (!item.isEmpty) onItem(item);
      } catch (_) {
        onError?.call();
      } finally {
        unawaited(_source.reset().catchError((_) {}));
      }
    }

    await _subscription?.cancel();
    _subscription = _source.changes().listen(
      (files) => unawaited(handle(files)),
      onError: (_) {},
    );
    try {
      await handle(await _source.initial());
    } catch (_) {
      // No share waiting, or the platform side is not there (tests, web).
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }

  Future<SharedItem> _toItem(List<SharedMediaFile> files) async {
    final texts = <String>[];
    Uint8List? photo;
    var name = 'shared.jpg';
    for (final file in files) {
      switch (file.type) {
        case SharedMediaType.text:
        case SharedMediaType.url:
          if (file.path.trim().isNotEmpty) texts.add(file.path.trim());
        case SharedMediaType.image:
          if (photo != null) continue;
          final bytes = await _source.read(file.path);
          final extension = file.path.split('.').last.toLowerCase();
          if (_sent.contains(extension) && bytes.length <= maxPhotoBytes) {
            photo = bytes;
            name = 'shared.$extension';
          } else {
            photo = await _redraw(bytes);
            name = 'shared.png';
          }
        case SharedMediaType.video:
        case SharedMediaType.file:
          break;
      }
      final message = file.message?.trim();
      if (message != null && message.isNotEmpty && !texts.contains(message)) {
        texts.add(message);
      }
    }
    return SharedItem(
      text: texts.isEmpty ? null : texts.join('\n'),
      photo: photo,
      photoName: name,
    );
  }

  /// A smaller PNG the server accepts (HEIC, large screenshots).
  static Future<Uint8List> _redraw(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    const side = 1600;
    final wide = descriptor.width >= descriptor.height;
    final codec = await descriptor.instantiateCodec(
      targetWidth: wide && descriptor.width > side ? side : null,
      targetHeight: !wide && descriptor.height > side ? side : null,
    );
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    if (data == null) throw StateError('decode');
    final png = data.buffer.asUint8List();
    if (png.length > maxPhotoBytes) throw StateError('size');
    return png;
  }
}
