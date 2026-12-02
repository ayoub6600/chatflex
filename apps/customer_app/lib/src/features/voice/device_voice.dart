import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'voice_session.dart';

/// A single recognizer per app: platform initialization retains its callbacks.
class DeviceVoice implements VoiceDevice {
  DeviceVoice._();
  static final instance = DeviceVoice._();
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  void Function()? _done;
  void Function()? _error;
  Completer<bool>? _starting;
  bool _initialized = false;
  Future<void> _playback = Future.value();
  int _playGeneration = 0;

  @override
  Future<List<String>> initialize() async {
    if (!_initialized) {
      final available = await _speech.initialize(
        onStatus: (status) {
          if (status == 'listening') _finishStarting(true);
          if (status == 'done' || status == 'notListening') _done?.call();
        },
        onError: (_) => _error?.call(),
        debugLogging: false,
      );
      if (!available) throw const VoiceDeviceFailure(VoiceProblem.permission);
      _initialized = true;
    }
    return (await _speech.locales()).map((locale) => locale.localeId).toList();
  }

  @override
  Future<void> listen({
    required String locale,
    required void Function(String, bool) onResult,
    required void Function(double) onLevel,
    required void Function() onDone,
    required void Function() onError,
  }) async {
    final starting = Completer<bool>();
    _starting = starting;
    _done = () {
      _finishStarting(false);
      onDone();
    };
    _error = () {
      _finishStarting(false);
      onError();
    };
    await _speech
        .listen(
          onResult: (result) =>
              onResult(result.recognizedWords, result.finalResult),
          onSoundLevelChange: (level) => onLevel((level + 2) / 12),
          listenOptions: SpeechListenOptions(
            localeId: locale,
            listenFor: const Duration(seconds: 30),
            pauseFor: const Duration(seconds: 3),
            partialResults: true,
            cancelOnError: true,
            listenMode: ListenMode.dictation,
          ),
        )
        .timeout(const Duration(seconds: 10));
    if (_speech.isListening && !starting.isCompleted) starting.complete(true);
    final active = await starting.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () => false,
    );
    if (!active) throw const VoiceDeviceFailure(VoiceProblem.unavailable);
  }

  void _finishStarting(bool active) {
    final starting = _starting;
    if (starting != null && !starting.isCompleted) starting.complete(active);
  }

  @override
  Future<void> stopListening() => _speech.stop();

  @override
  Future<void> cancelListening() async {
    _finishStarting(false);
    _done = null;
    _error = null;
    await _speech.cancel();
  }

  @override
  Future<void> speak(
    String text,
    String language,
    void Function() onStarted,
  ) async {
    final generation = ++_playGeneration;
    final locales = (await _tts.getLanguages as List).whereType<String>();
    if (generation != _playGeneration) return;
    final locale = VoiceSession.localeFor(locales, language);
    if (locale == null) throw const VoiceDeviceFailure(VoiceProblem.language);
    await _tts.setLanguage(locale);
    await _tts.setSpeechRate(.48);
    await _tts.awaitSpeakCompletion(true);
    if (generation != _playGeneration) return;
    _tts.setStartHandler(() {
      if (generation == _playGeneration) onStarted();
    });
    _playback = _tts
        .speak(text)
        .then<void>((result) {
          if (result != 1) {
            throw const VoiceDeviceFailure(VoiceProblem.playback);
          }
        })
        .timeout(const Duration(seconds: 120));
    await _playback;
  }

  @override
  Future<void> stopSpeaking() async {
    _playGeneration++;
    _tts.setStartHandler(() {});
    await _tts.stop();
  }
}
