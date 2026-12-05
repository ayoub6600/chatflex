import 'dart:async';

import 'package:flutter/services.dart';

/// The live call's audio, native on both platforms (AppDelegate.swift `CallAudio`, android CallAudio.kt):
/// - ONE voice-processing unit records the mic (16 kHz mono PCM16, echo cancellation + noise suppression) and plays the
///   agent (24 kHz mono PCM16), so the echo canceller hears exactly what is played and the customer can interrupt by
///   speaking, even on the loudspeaker;
/// - iOS: AVAudioSession playAndRecord / voiceChat (+ Bluetooth), kept alive in the background by UIBackgroundModes audio;
/// - Android: MODE_IN_COMMUNICATION + a microphone foreground service with an ongoing notification while the call is on.
///
/// Recording (Team calls v2: every call, see [startRecording]): one mono AAC-LC 16 kHz .m4a = the mic AFTER the native
/// echo canceller + the agent's PCM the player really rendered (never the speaker picked up again), summed on the mic
/// timeline — so a recording can never bring the echo back. Audio dropped by a barge-in flush is never in it; the
/// room ambience and the native ring loop are other nodes and are not in it either. A recording failure never stops
/// the call. [stopRecording] closes one file while the call goes on (a transfer: each agent's part is its own file).
class CallAudio {
  static const _methods = MethodChannel('otlop/call_audio');
  static const _events = EventChannel('otlop/call_audio/events');

  static Stream<dynamic>? _stream;

  /// Mic frames (Uint8List PCM16 16 kHz) and native notices (Map: {type: interrupted|resumed|route|error, ...}).
  static Stream<dynamic> get events => _stream ??= _events.receiveBroadcastStream();

  static Future<void> start({required bool speaker, required String notificationTitle, required String notificationText}) =>
      _methods.invokeMethod('start', {'speaker': speaker, 'title': notificationTitle, 'text': notificationText});

  /// Queue agent audio (PCM16 little-endian, 24 kHz mono).
  static Future<void> play(Uint8List pcm24k) => _methods.invokeMethod('play', {'bytes': pcm24k});

  /// Drop everything queued and stop the agent's voice now (the customer interrupted).
  static Future<void> flush() => _methods.invokeMethod('flush');

  /// Loop [pcm24k] under the agent's voice at [gain] (linear), mixed in the SAME native output as the voice, so the
  /// echo canceller removes it from the mic too (a separate player would make the agent hear the room and stop).
  static Future<void> setAmbience(Uint8List pcm24k, double gain) => _methods.invokeMethod('setAmbience', {'bytes': pcm24k, 'gain': gain});

  static Future<void> stopAmbience() => _methods.invokeMethod('stopAmbience');

  /// Loops [pcm24k] (one ring + its pause, see `ringLoop`) natively until [stopRing], in the same output as the voice;
  /// it survives the engine restarting on a route change (the rings were swallowed at the start of build 36's calls).
  /// False where the platform has no ring loop (then the rings are played one by one).
  static Future<bool> startRing(Uint8List pcm24k) async {
    try {
      await _methods.invokeMethod('startRing', {'bytes': pcm24k});
      return true;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stopRing() async {
    try {
      await _methods.invokeMethod('stopRing');
    } catch (_) {
      // no ring loop on this platform / audio already stopped
    }
  }

  static Future<void> setSpeaker(bool on) => _methods.invokeMethod('setSpeaker', {'on': on});

  /// Starts recording the running call into [path] (.m4a); true when it really started.
  static Future<bool> startRecording(String path) async {
    try {
      return await _methods.invokeMethod<bool>('startRecording', {'path': path}) == true;
    } catch (_) {
      return false;
    }
  }

  /// Finishes the running recording and returns its path (null when nothing was recorded); the call audio goes on.
  static Future<String?> stopRecording() async {
    try {
      final r = await _methods.invokeMethod<dynamic>('stopRecording');
      return r is String && r.isNotEmpty ? r : null;
    } catch (_) {
      return null;
    }
  }

  /// Muted: the customer's mic is silence in the recording too (the mic frames are not sent to the agent either).
  static Future<void> setMuted(bool on) async {
    try {
      await _methods.invokeMethod('setMuted', {'on': on});
    } catch (_) {}
  }

  /// Stops the call audio; returns the finished recording's path (null when nothing was recorded).
  static Future<String?> stop() async {
    try {
      final r = await _methods.invokeMethod<dynamic>('stop');
      return r is String && r.isNotEmpty ? r : null;
    } catch (_) {
      return null;
    }
  }
}
