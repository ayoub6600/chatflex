import 'dart:io';
import 'dart:ui' as ui;

import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Gets a picture's original bytes; replaced in tests.
typedef PictureFetcher = Future<Uint8List> Function(Uri url);

/// Writes a picture into the phone's gallery; replaced in tests. Returns
/// false when this phone can't (then the share sheet is used instead).
typedef GalleryWriter = Future<bool> Function(Uint8List bytes, String name);

/// Hands files to the system share sheet; replaced in tests.
typedef FileSharer = Future<void> Function(
  List<XFile> files,
  String? text,
  Rect? origin,
);

/// Saving and sharing a picture at the quality it was drawn, never a
/// screenshot of the bubble and never the link.
class PictureSaver {
  PictureSaver({
    PictureFetcher? fetch,
    GalleryWriter? gallery,
    FileSharer? share,
  }) : _fetch = fetch ?? _download,
       _gallery = gallery ?? _androidGallery,
       _share = share ?? _systemShare;

  static PictureSaver instance = PictureSaver();

  final PictureFetcher _fetch;
  final GalleryWriter _gallery;
  final FileSharer _share;

  static Future<Uint8List> _download(Uri url) async {
    final response = await Dio().get<List<int>>(
      url.toString(),
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data ?? const []);
  }

  /// Android 11+ lets an app add its own pictures to Pictures/ without any
  /// permission, and the gallery shows them. Other phones use the share sheet
  /// (on iPhone «حفظ الصورة» puts it in Photos at full quality).
  static Future<bool> _androidGallery(Uint8List bytes, String name) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final folder = Directory('/storage/emulated/0/Pictures/ChatFlex');
      await folder.create(recursive: true);
      await File('${folder.path}/$name').writeAsBytes(bytes, flush: true);
      return true;
    } on FileSystemException {
      // Older Android: the person picks the folder (Pictures, Downloads).
      final saved = await FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
        dialogTitle: 'احفظ الصورة',
      );
      return saved != null;
    }
  }

  static Future<void> _systemShare(
    List<XFile> files,
    String? text,
    Rect? origin,
  ) => SharePlus.instance.share(
    ShareParams(files: files, text: text, sharePositionOrigin: origin),
  );

  static String fileName(Uri url, int index) {
    final last = url.pathSegments.isEmpty ? '' : url.pathSegments.last;
    final dot = last.lastIndexOf('.');
    final ext = dot < 0 ? 'jpg' : last.substring(dot + 1).toLowerCase();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    return 'ChatFlex-$stamp${index == 0 ? '' : '-$index'}.$ext';
  }

  static String _mime(String name) => switch (name.split('.').last) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    _ => 'image/jpeg',
  };

  Future<List<XFile>> _files(List<Uri> urls, {bool mark = false}) async => [
    for (final (i, url) in urls.indexed)
      await () async {
        var name = fileName(url, i);
        var bytes = await _fetch(url);
        if (mark) {
          bytes = await watermark(bytes);
          name = name.replaceFirst(RegExp(r'\.\w+$'), '.png');
        }
        return XFile.fromData(bytes, name: name, mimeType: _mime(name));
      }(),
  ];

  /// The picture with a small «ChatFlex 🐙» in its bottom corner, at its
  /// full size (PNG). The picture is returned as it was if it can't be read.
  static Future<Uint8List> watermark(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final picture = (await codec.getNextFrame()).image;
      final width = picture.width.toDouble();
      final height = picture.height.toDouble();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..drawImage(picture, Offset.zero, Paint());
      final size = (width / 28).clamp(14.0, 64.0);
      final text = TextPainter(
        text: TextSpan(
          text: 'ChatFlex 🐙',
          style: TextStyle(
            color: Colors.white.withValues(alpha: .85),
            fontSize: size,
            fontWeight: FontWeight.w700,
            shadows: const [Shadow(blurRadius: 6, color: Colors.black54)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(
        canvas,
        Offset(
          width - text.width - size * .8,
          height - text.height - size * .6,
        ),
      );
      final marked = await recorder.endRecording().toImage(
        picture.width,
        picture.height,
      );
      final png = await marked.toByteData(format: ui.ImageByteFormat.png);
      picture.dispose();
      marked.dispose();
      return png == null ? bytes : png.buffer.asUint8List();
    } catch (_) {
      return bytes;
    }
  }

  /// «شارك»: the original picture files, with the reply's words as caption.
  Future<void> share(
    BuildContext context,
    List<Uri> urls, {
    String? text,
    bool mark = false,
  }) async {
    final origin = _origin(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = context.l10n.requestFailed;
    if (kIsWeb) {
      await launchUrl(urls.first);
      return;
    }
    try {
      await _share(await _files(urls, mark: mark), text, origin);
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  /// «احفظ»: straight into the gallery where the phone allows it.
  Future<void> save(BuildContext context, Uri url, {bool mark = false}) async {
    final origin = _origin(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = context.l10n.requestFailed;
    if (kIsWeb) {
      await launchUrl(url);
      return;
    }
    try {
      final file = (await _files([url], mark: mark)).single;
      final name = file.name;
      final bytes = await file.readAsBytes();
      if (await _gallery(bytes, name)) {
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('انحفظت في الاستوديو ✅')),
          );
        return;
      }
      await _share(
        [XFile.fromData(bytes, name: name, mimeType: _mime(name))],
        null,
        origin,
      );
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  static Rect? _origin(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }
}

/// Long press on a picture: save it or share it.
Future<void> showPictureMenu(BuildContext context, Uri url) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('picture-save'),
              leading: const Icon(Icons.download_rounded),
              title: const Text('احفظ الصورة'),
              onTap: () {
                Navigator.pop(sheet);
                PictureSaver.instance.save(context, url);
              },
            ),
            ListTile(
              key: const ValueKey('picture-share'),
              leading: const Icon(Icons.ios_share_rounded),
              title: const Text('شارك الصورة'),
              onTap: () {
                Navigator.pop(sheet);
                PictureSaver.instance.share(context, [url]);
              },
            ),
          ],
        ),
      ),
    );
