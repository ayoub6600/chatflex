import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Browser: download [text] as a file called [name].
Future<bool> saveTextFile(String name, String text) async {
  final blob = web.Blob(
    [text.toJS].toJS,
    web.BlobPropertyBag(type: 'application/x-ndjson;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  web.HTMLAnchorElement()
    ..href = url
    ..download = name
    ..click();
  web.URL.revokeObjectURL(url);
  return true;
}
