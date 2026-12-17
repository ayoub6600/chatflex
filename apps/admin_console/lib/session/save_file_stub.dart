import 'package:flutter/services.dart';

/// Desktop: copy the file's text so it can be pasted into a file.
Future<bool> saveTextFile(String name, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  return false;
}
