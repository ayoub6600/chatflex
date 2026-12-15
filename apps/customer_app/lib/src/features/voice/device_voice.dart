import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'voice_session.dart';

/// The phone's own speech recognition and voice. A single instance per app:
/// platform initialization retains its callbacks.
///
/// The phone voice is only the fallback for when the natural server voice is
/// not configured or fails.
class DeviceVoice implements VoiceDevice {
  DeviceVoice._();
  static final instance = DeviceVoice._();
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  void Function()? _done;
  void Function()? _error;
  Completer<bool>? _starting;
  bool _initialized = false;
  bool _ttsReady = false;
  Future<void> _playback = Future.value();
  int _playGeneration = 0;
  bool _speaking = false;
  final _clock = Stopwatch()..start();
  int _lastWordMs = -100000;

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
    Duration? listenFor,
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
            listenFor: listenFor ?? const Duration(seconds: 60),
            pauseFor: listenFor ?? const Duration(milliseconds: 2200),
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

  /// Plays through the speaker even when the ring/silent switch is on silent,
  /// and picks the best quality voice the phone has for the language.
  Future<void> _prepare(String locale) async {
    // Every time, not once: after the microphone stops listening, iOS can
    // move the sound to the small earpiece instead of the loudspeaker.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await _tts.setSharedInstance(true);
      await _tts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playAndRecord,
        [
          IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
        ],
        IosTextToSpeechAudioMode.voicePrompt,
      );
    }
    if (!_ttsReady) {
      _tts.setProgressHandler((_, _, _, _) {
        _lastWordMs = _clock.elapsedMilliseconds;
      });
      _ttsReady = true;
    }
    await _tts.setLanguage(locale);
    try {
      final voices = (await _tts.getVoices as List? ?? const [])
          .whereType<Map>()
          .where(
            (voice) => '${voice['locale']}'
                .toLowerCase()
                .replaceAll('_', '-')
                .startsWith(locale.toLowerCase().replaceAll('_', '-')),
          )
          .toList();
      int rank(Map voice) => switch ('${voice['quality']}') {
        'premium' => 3,
        'enhanced' => 2,
        _ => 1,
      };
      voices.sort((a, b) => rank(b).compareTo(rank(a)));
      if (voices.isNotEmpty) {
        await _tts.setVoice({
          'name': '${voices.first['name']}',
          'locale': '${voices.first['locale']}',
        });
      }
    } catch (_) {
      // Keep the default voice for the language.
    }
    await _tts.setSpeechRate(.5);
    await _tts.setPitch(1.05);
  }

  @override
  Future<void> speakGreeting(
    String text,
    String language,
    void Function() onStarted,
  ) => speak(text, language, onStarted);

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
    await _prepare(locale);
    await _tts.awaitSpeakCompletion(true);
    if (generation != _playGeneration) return;
    _tts.setStartHandler(() {
      if (generation != _playGeneration) return;
      _speaking = true;
      onStarted();
    });
    try {
      _playback = _tts
          .speak(text)
          .then<void>((result) {
            if (result != 1) {
              throw const VoiceDeviceFailure(VoiceProblem.playback);
            }
          })
          .timeout(const Duration(seconds: 120));
      await _playback;
    } finally {
      if (generation == _playGeneration) _speaking = false;
    }
  }

  @override
  double get mouth {
    if (!_speaking) return 0;
    // Phone voices give word boundaries, not loudness: open on each word and
    // let it chatter while the word lasts.
    final now = _clock.elapsedMilliseconds;
    final sinceWord = (now - _lastWordMs).clamp(0, 100000);
    final word = math.exp(-sinceWord / 260);
    final chatter = .5 + .5 * math.sin(now / 1000 * 2 * math.pi * 5.5);
    return (.15 + .85 * word * (.45 + .55 * chatter)).clamp(0, 1);
  }

  @override
  Future<void> stopSpeaking() async {
    _playGeneration++;
    _speaking = false;
    _tts.setStartHandler(() {});
    await _tts.stop();
  }
}
