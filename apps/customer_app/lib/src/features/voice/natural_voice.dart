import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'package:audioplayers/audioplayers.dart';

import 'speech_buffer.dart';
import 'speech_buffer_web.dart' if (dart.library.io) 'speech_buffer_io.dart';
import 'voice_session.dart';

abstract interface class SpeechPlayback {
  Future<void> play(Uint8List audio, void Function() onStarted);
  Future<void> stop();
  Future<void> dispose();

  /// Mouth opening (0 to 1) matching the loudness of what is playing now.
  double get mouth;
}

/// Loudness of 16-bit PCM WAV audio in 20 ms steps, scaled 0 to 1, so the
/// character's mouth follows the real voice.
List<double> speechEnvelope(Uint8List wav, {int stepMs = 20}) {
  if (wav.length < 44) return const [];
  final data = ByteData.sublistView(wav);
  var offset = 12;
  var rate = 24000;
  var channels = 1;
  var bits = 16;
  while (offset + 8 <= wav.length) {
    final id = String.fromCharCodes(wav, offset, offset + 4);
    final size = data.getUint32(offset + 4, Endian.little);
    final body = offset + 8;
    if (id == 'fmt ' && body + 16 <= wav.length) {
      channels = data.getUint16(body + 2, Endian.little);
      rate = data.getUint32(body + 4, Endian.little);
      bits = data.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      if (bits != 16 || channels < 1 || rate <= 0) return const [];
      final end = math.min(wav.length, body + size);
      final frame = 2 * channels;
      final step = math.max(1, rate * stepMs ~/ 1000) * frame;
      final levels = <double>[];
      for (var at = body; at + frame <= end; at += step) {
        var sum = 0.0;
        var count = 0;
        for (var i = at; i + 1 < math.min(end, at + step); i += frame) {
          final sample = data.getInt16(i, Endian.little) / 32768;
          sum += sample * sample;
          count++;
        }
        levels.add(count == 0 ? 0 : math.sqrt(sum / count));
      }
      final peak = levels.fold<double>(0, math.max);
      if (peak <= 0) return levels;
      // Soft-knee so quiet syllables still move the mouth.
      return [
        for (final level in levels)
          math.pow((level / peak).clamp(0, 1), .6).toDouble(),
      ];
    }
    offset = body + size + (size.isOdd ? 1 : 0);
  }
  return const [];
}

/// The natural server voice for replies, with the phone's voice as a fallback
/// so a conversation never goes silent.
class NaturalVoice implements VoiceDevice, EarlySpeech {
  NaturalVoice({
    required this.recognizer,
    required this.render,
    required this.playback,
    this.greetingAudio,
    this.fallback,
    this.preview,
    this.renderRest,
  });
  final VoiceDevice recognizer;
  final Future<Uint8List> Function() render;

  /// The opening sentence of a reply still being written.
  final Future<Uint8List> Function(String sentence)? preview;

  /// The saved reply without the opening sentence already played (empty when
  /// nothing is left).
  final Future<Uint8List> Function(String after)? renderRest;
  Future<bool>? _early;
  String? _earlyText;
  int _earlyGeneration = 0;
  final Future<Uint8List> Function()? greetingAudio;
  final SpeechPlayback playback;
  final VoiceDevice? fallback;
  int _generation = 0;
  bool _disposed = false;
  bool _fallbackSpeaking = false;
  Future<Uint8List>? _greeting;

  /// Starts fetching the greeting early so it plays the moment the panel opens.
  void prefetchGreeting() {
    final load = greetingAudio;
    if (load != null) _greeting ??= load()..ignore();
  }

  @override
  Future<List<String>> initialize() => recognizer.initialize();
  @override
  Future<void> listen({
    required String locale,
    required void Function(String, bool) onResult,
    required void Function(double) onLevel,
    required void Function() onDone,
    required void Function() onError,
    Duration? listenFor,
  }) => recognizer.listen(
    locale: locale,
    onResult: onResult,
    onLevel: onLevel,
    onDone: onDone,
    onError: onError,
    listenFor: listenFor,
  );
  @override
  Future<void> stopListening() => recognizer.stopListening();
  @override
  Future<void> cancelListening() => recognizer.cancelListening();

  @override
  Future<void> speak(String text, String language, void Function() onStarted) =>
      _play(render, text, language, onStarted);

  @override
  Future<void> speakGreeting(
    String text,
    String language,
    void Function() onStarted,
  ) {
    final load = greetingAudio;
    if (load == null) return _fallbackSpeak(text, language, onStarted);
    return _play(() => _greeting ??= load(), text, language, onStarted);
  }

  Future<void> _play(
    Future<Uint8List> Function() audio,
    String text,
    String language,
    void Function() onStarted,
  ) async {
    if (_disposed) return;
    final generation = ++_generation;
    Uint8List bytes;
    try {
      bytes = await audio();
    } catch (_) {
      if (_disposed || generation != _generation) return;
      return _fallbackSpeak(text, language, onStarted);
    }
    if (_disposed || generation != _generation) return;
    var started = false;
    try {
      await playback.play(bytes, () {
        started = true;
        if (!_disposed && generation == _generation) onStarted();
      });
    } catch (_) {
      if (_disposed || generation != _generation || started) rethrow;
      return _fallbackSpeak(text, language, onStarted);
    }
  }

  Future<void> _fallbackSpeak(
    String text,
    String language,
    void Function() onStarted,
  ) async {
    final voice = fallback;
    if (voice == null) throw const VoiceDeviceFailure(VoiceProblem.playback);
    _fallbackSpeaking = true;
    try {
      await voice.speak(text, language, onStarted);
    } finally {
      _fallbackSpeaking = false;
    }
  }

  @override
  bool startEarly(String sentence, void Function() onStarted) {
    final load = preview;
    if (_disposed || load == null || renderRest == null) return false;
    final generation = ++_generation;
    _earlyText = sentence;
    _earlyGeneration = generation;
    _early = () async {
      try {
        final bytes = await load(sentence);
        if (_disposed || generation != _generation || bytes.isEmpty) {
          return false;
        }
        await playback.play(bytes, () {
          if (!_disposed && generation == _generation) onStarted();
        });
        return true;
      } catch (_) {
        return false;
      }
    }();
    return true;
  }

  @override
  Future<void> speakAfterEarly(
    String answer,
    String language,
    void Function() onStarted,
  ) async {
    final early = _early;
    final sentence = _earlyText;
    final generation = _earlyGeneration;
    _early = null;
    _earlyText = null;
    final rest = renderRest;
    if (early == null || sentence == null || rest == null) {
      return speak(answer, language, onStarted);
    }
    // Fetch the rest while the opening sentence is still playing.
    final restAudio = rest(sentence)..ignore();
    final played = await early;
    if (_disposed || generation != _generation) return;
    if (!played) return speak(answer, language, onStarted);
    final remainder = answer.startsWith(sentence)
        ? answer.substring(sentence.length).trim()
        : answer;
    Uint8List bytes;
    try {
      bytes = await restAudio;
    } catch (_) {
      if (_disposed || generation != _generation || remainder.isEmpty) return;
      return _fallbackSpeak(remainder, language, () {});
    }
    if (_disposed || generation != _generation || bytes.isEmpty) return;
    await playback.play(bytes, () {});
  }

  @override
  double get mouth =>
      _fallbackSpeaking ? (fallback?.mouth ?? 0) : playback.mouth;

  @override
  Future<void> stopSpeaking() async {
    _generation++;
    _early = null;
    _earlyText = null;
    await Future.wait([
      playback.stop(),
      if (fallback != null) fallback!.stopSpeaking(),
    ]);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    await playback.dispose();
  }
}

class NaturalSpeechPlayback implements SpeechPlayback {
  NaturalSpeechPlayback({SpeechBufferFactory? prepare})
    : _prepare = prepare ?? prepareSpeechAudio;
  final SpeechBufferFactory _prepare;
  AudioPlayer? _player;
  PreparedSpeechAudio? _buffer;
  Completer<void>? _done;
  int _generation = 0;
  bool _disposed = false;
  List<double> _envelope = const [];
  final _clock = Stopwatch();

  /// Speech plays from the loudspeaker even when the phone is on silent and
  /// while the microphone is in use. Set again before every reply: when the
  /// microphone stops listening, iOS can fall back to the small earpiece.
  static Future<void> _audioContext() async {
    try {
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playAndRecord,
            options: const {
              AVAudioSessionOptions.defaultToSpeaker,
              AVAudioSessionOptions.allowBluetooth,
              AVAudioSessionOptions.allowAirPlay,
            },
          ),
          android: const AudioContextAndroid(
            contentType: AndroidContentType.speech,
            usageType: AndroidUsageType.assistant,
            audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          ),
        ),
      );
    } catch (_) {
      if (kDebugMode) debugPrint('ChatFlex: audio context unavailable');
    }
  }

  @override
  double get mouth {
    if (!_clock.isRunning || _envelope.isEmpty) return 0;
    final index = _clock.elapsedMilliseconds ~/ 20;
    if (index >= _envelope.length) return 0;
    // Average with the next step: smoother lips, a touch ahead of the sound.
    final next = math.min(index + 1, _envelope.length - 1);
    return (_envelope[index] * .5 + _envelope[next] * .5).clamp(0, 1);
  }

  @override
  Future<void> play(Uint8List audio, void Function() onStarted) async {
    if (_disposed) return;
    final generation = ++_generation;
    final prepared = await _prepare(audio);
    if (_disposed || generation != _generation) {
      await prepared.clear();
      return;
    }
    _buffer = prepared;
    await _audioContext();
    _envelope = speechEnvelope(audio);
    final player = _player ??= AudioPlayer();
    final done = Completer<void>();
    unawaited(done.future.catchError((_) {}));
    _done = done;
    var began = false;
    final states = player.onPlayerStateChanged.listen(
      (state) {
        if (!_disposed &&
            generation == _generation &&
            state == PlayerState.playing &&
            !began) {
          began = true;
          _clock
            ..reset()
            ..start();
          onStarted();
        }
      },
      onError: (Object error) {
        if (!done.isCompleted) done.completeError(error);
      },
    );
    final completed = player.onPlayerComplete.listen(
      (_) {
        if (!done.isCompleted) done.complete();
      },
      onError: (Object error) {
        if (!done.isCompleted) done.completeError(error);
      },
    );
    try {
      await player.setSource(prepared.source);
      if (_disposed || generation != _generation) return;
      await player.resume();
      await done.future.timeout(const Duration(seconds: 120));
    } finally {
      if (generation == _generation) _clock.stop();
      await states.cancel();
      await completed.cancel();
      try {
        if (generation == _generation) {
          await player.stop();
          _buffer = null;
        }
      } finally {
        await prepared.clear();
      }
    }
  }

  @override
  Future<void> stop() async {
    ++_generation;
    _clock.stop();
    final done = _done;
    if (done != null && !done.isCompleted) done.complete();
    final buffer = _buffer;
    _buffer = null;
    try {
      await _player?.stop();
    } finally {
      await buffer?.clear();
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stop();
    await _player?.dispose();
  }
}
