import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

class PreparedSpeechAudio {
  const PreparedSpeechAudio(this.source, this.clear);
  final Source source;
  final Future<void> Function() clear;
}

typedef SpeechBufferFactory = Future<PreparedSpeechAudio> Function(Uint8List);
