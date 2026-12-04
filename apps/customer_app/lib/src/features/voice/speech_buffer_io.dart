import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';

import 'speech_buffer.dart';

Future<PreparedSpeechAudio> prepareSpeechAudio(
  Uint8List bytes, {
  Directory? tempDirectory,
}) async {
  final temp = tempDirectory ?? await getTemporaryDirectory();
  // Only this app's expired generated voice directories; never user documents.
  await for (final entry in temp.list(followLinks: false)) {
    if (entry is Directory &&
        entry.uri.pathSegments
            .where((p) => p.isNotEmpty)
            .last
            .startsWith('chatflex-voice-')) {
      try {
        if (DateTime.now().difference((await entry.stat()).modified) >
            const Duration(minutes: 15)) {
          await entry.delete(recursive: true);
        }
      } catch (_) {
        /* A concurrent player may already have cleared it. */
      }
    }
  }
  final directory = await temp.createTemp('chatflex-voice-');
  try {
    final file = File('${directory.path}/speech.wav');
    await file.writeAsBytes(bytes, flush: true);
    var cleared = false;
    return PreparedSpeechAudio(
      DeviceFileSource(file.path, mimeType: 'audio/wav'),
      () async {
        if (cleared) return;
        cleared = true;
        if (await directory.exists()) await directory.delete(recursive: true);
      },
    );
  } catch (_) {
    if (await directory.exists()) await directory.delete(recursive: true);
    rethrow;
  }
}
