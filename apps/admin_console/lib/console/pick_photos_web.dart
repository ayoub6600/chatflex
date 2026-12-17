import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// A picture the owner picked: its file name and bytes.
typedef PickedPhoto = ({String name, Uint8List bytes});

/// Browser: opens the phone's gallery or camera (several pictures at once).
Future<List<PickedPhoto>> pickPhotos() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*'
    ..multiple = true;
  final picked = Completer<web.FileList?>();
  input.onchange = ((web.Event _) => picked.complete(input.files)).toJS;
  input.click();
  final files = await picked.future;
  if (files == null) return const [];
  final photos = <PickedPhoto>[];
  for (var i = 0; i < files.length; i++) {
    final file = files.item(i);
    if (file == null) continue;
    final buffer = await file.arrayBuffer().toDart;
    photos.add((name: file.name, bytes: buffer.toDart.asUint8List()));
  }
  return photos;
}
