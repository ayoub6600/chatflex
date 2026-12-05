import 'dart:async';

import 'package:flutter/services.dart';

/// The live call's audio on the phone (iOS `CallAudio` in AppDelegate.swift):
/// one echo-cancelled unit records the mic (16 kHz PCM16) and plays the
/// octopus (24 kHz PCM16), so the customer can interrupt on the loudspeaker.
abstract class CallAudioPort {
  /// Mic frames (Uint8List) and notices (Map {type: route|interrupted|resumed|error}).
  Stream<Object?> get events;
  Future<void> start({required bool speaker});
  Future<void> play(Uint8List pcm24k);
  Future<void> flush();
  Future<void> setSpeaker(bool on);
  Future<void> stop();
}

class NativeCallAudio implements CallAudioPort {
  static const _methods = MethodChannel('chatflex/call_audio');
  static const _events = EventChannel('chatflex/call_audio/events');
  static Stream<Object?>? _stream;

  @override
  Stream<Object?> get events =>
      _stream ??= _events.receiveBroadcastStream().cast<Object?>();

  @override
  Future<void> start({required bool speaker}) =>
      _methods.invokeMethod('start', {'speaker': speaker});

  @override
  Future<void> play(Uint8List pcm24k) =>
      _methods.invokeMethod('play', {'bytes': pcm24k});

  @override
  Future<void> flush() => _methods.invokeMethod('flush');

  @override
  Future<void> setSpeaker(bool on) =>
      _methods.invokeMethod('setSpeaker', {'on': on});

  @override
  Future<void> stop() async {
    try {
      await _methods.invokeMethod('stop');
    } catch (_) {}
  }
}
