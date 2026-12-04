import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

import 'speech_buffer.dart';

Future<PreparedSpeechAudio> prepareSpeechAudio(Uint8List bytes) async =>
    PreparedSpeechAudio(BytesSource(bytes, mimeType: 'audio/wav'), () async {});
