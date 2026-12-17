import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:record/record.dart';

/// Spoken editing words in voice typing: «نقطة», «سطر جديد», «امسح آخر كلمة»…
class DictationCommands {
  const DictationCommands._();

  /// Said anywhere, these are always commands (nobody dictates them as words).
  static const _anywhere = <String, String>{
    'سطر جديد': '\n',
    'new line': '\n',
    'علامة استفهام': '؟',
    'علامة الاستفهام': '؟',
    'علامة تعجب': '!',
    'علامة التعجب': '!',
    'question mark': '?',
    'امسح آخر كلمة': '\u0008',
    'امسح اخر كلمة': '\u0008',
    'امسح الكلمة': '\u0008',
  };

  /// Only commands at the end of a phrase («حطيت نقطة على الحرف» stays words).
  static const _atEnd = <String, String>{
    'نقطة': '.',
    'نقطه': '.',
    'فاصلة': '،',
    'فاصله': '،',
    'فصلة': '،',
    'period': '.',
    'comma': ',',
  };

  /// [base] is what is already in the box; [phrase] what was just heard.
  /// Returns the box's new text.
  static String apply(String base, String phrase) {
    var words = phrase.trim().split(RegExp(r'\s+'));
    if (words.length == 1 && words.first.isEmpty) return base;
    var out = base;
    void addWord(String word) {
      if (out.isEmpty || out.endsWith('\n')) {
        out += word;
      } else {
        out += ' $word';
      }
    }

    void addMark(String mark) {
      if (mark == '\u0008') {
        out = out.trimRight();
        final cut = out.lastIndexOf(RegExp(r'[\s]'));
        out = cut < 0 ? '' : out.substring(0, cut + 1).trimRight();
        return;
      }
      if (mark == '\n') {
        out = '${out.trimRight()}\n';
        return;
      }
      out = out.trimRight() + mark;
    }

    var i = 0;
    while (i < words.length) {
      String? matched;
      var length = 0;
      for (final size in const [3, 2]) {
        if (i + size > words.length) continue;
        final said = _bare(words.sublist(i, i + size).join(' '));
        final mark = _anywhere[said];
        if (mark != null) {
          matched = mark;
          length = size;
          break;
        }
      }
      final last = i == words.length - 1;
      final single = _bare(words[i]);
      if (matched == null && last && _atEnd.containsKey(single)) {
        matched = _atEnd[single];
        length = 1;
      }
      // «نقطة» right before another command is a command too («نقطة سطر جديد»).
      if (matched == null && _atEnd.containsKey(single) && !last) {
        final next = _bare(words.skip(i + 1).take(3).join(' '));
        if (_anywhere.keys.any(next.startsWith)) {
          matched = _atEnd[single];
          length = 1;
        }
      }
      if (matched != null) {
        addMark(matched);
        i += length;
      } else {
        addWord(words[i]);
        i++;
      }
    }
    return out;
  }

  static String _bare(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[.،,!؟?]'), '')
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .trim();
}

/// Where the microphone's sound comes from (the phone, or a fake in tests):
/// 16 kHz mono 16-bit PCM chunks.
abstract class DictationAudio {
  Future<bool> hasPermission();
  Future<Stream<Uint8List>> start();
  Future<void> stop();
}

class RecorderDictationAudio implements DictationAudio {
  AudioRecorder? _recorder;

  @override
  Future<bool> hasPermission() =>
      (_recorder ??= AudioRecorder()).hasPermission();

  @override
  Future<Stream<Uint8List>> start() async {
    final recorder = _recorder ??= AudioRecorder();
    return recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: ServerDictation.sampleRate,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
      ),
    );
  }

  @override
  Future<void> stop() async {
    final recorder = _recorder;
    _recorder = null;
    if (recorder == null) return;
    try {
      await recorder.stop();
    } catch (_) {}
    await recorder.dispose();
  }
}

/// Sends one phrase (WAV) to the strong engine and returns its words.
typedef PhraseTranscriber = Future<String> Function(
  Uint8List wav,
  String before,
  bool partial,
);

/// Voice typing with a strong engine: the microphone is cut into phrases at
/// the speaker's pauses, each phrase is written by the server (Whisper large
/// v3 / Gemini), and a phrase still being spoken gets an early look so words
/// appear while talking. Phrases land in the order they were said.
class ServerDictation {
  ServerDictation({
    required this.audio,
    required this.transcribe,
    required this.onText,
    required this.onLevel,
    required this.onTrouble,
    this.before = '',
  });

  static const sampleRate = 16000;
  static const _bytesPerSecond = sampleRate * 2;

  /// A pause this long ends a phrase.
  static const pauseToCut = Duration(milliseconds: 650);

  /// A phrase is cut here even without a pause.
  static const longestPhrase = Duration(seconds: 14);

  /// Sound kept from just before speech starts, so the first syllable isn't lost.
  static const _preRoll = Duration(milliseconds: 300);

  /// Early looks at a long phrase: the first after this much speech, then this often.
  static const firstPeek = Duration(milliseconds: 1500);
  static const peekEvery = Duration(milliseconds: 2200);

  final DictationAudio audio;
  final PhraseTranscriber transcribe;

  /// The box's dictated text so far (phrases done, in order) and the phrase
  /// being spoken (an early guess, may change).
  final void Function(String committed, String partial) onText;
  final void Function(double level) onLevel;

  /// A phrase could not be written even after retrying.
  final void Function() onTrouble;

  /// What was in the box before dictation (helps the engine follow on).
  final String before;

  StreamSubscription<Uint8List>? _sub;
  final _phrase = BytesBuilder(copy: false);
  final _recent = <Uint8List>[];
  int _recentBytes = 0;
  bool _speaking = false;
  int _silentBytes = 0;
  int _voicedBytes = 0;
  int _peekedAt = 0;
  bool _peeking = false;
  bool _peeksOff = false;
  double _floor = .01;
  double _smooth = 0;
  String _committed = '';
  String _partial = '';
  int _phraseNo = 0;
  final _pending = <Future<void>>[];
  Future<void> _order = Future.value();
  bool _closed = false;

  String get committed => _committed;

  Future<void> start() async {
    final stream = await audio.start();
    _sub = stream.listen(_chunk, onError: (_) => onTrouble());
  }

  void _chunk(Uint8List bytes) {
    if (_closed || bytes.isEmpty) return;
    final rms = _rms(bytes);
    // The room's own noise, learned slowly while nobody talks.
    if (!_speaking) _floor = _floor * .97 + rms * .03;
    final voiced = rms > math.max(.012, _floor * 2.6);
    final level = ((rms - _floor) / .12).clamp(0.0, 1.0);
    _smooth += (level - _smooth) * .5;
    onLevel(_smooth);

    if (!_speaking) {
      _recent.add(bytes);
      _recentBytes += bytes.length;
      while (_recentBytes - _recent.first.length >
          _preRoll.inMilliseconds * _bytesPerSecond ~/ 1000) {
        _recentBytes -= _recent.removeAt(0).length;
      }
      if (!voiced) return;
      _speaking = true;
      _silentBytes = 0;
      _voicedBytes = 0;
      _peekedAt = 0;
      for (final chunk in _recent) {
        _phrase.add(chunk);
      }
      _recent.clear();
      _recentBytes = 0;
      return;
    }
    _phrase.add(bytes);
    if (voiced) {
      _silentBytes = 0;
      _voicedBytes += bytes.length;
    } else {
      _silentBytes += bytes.length;
    }
    final silence = _silentBytes * 1000 ~/ _bytesPerSecond;
    final length = _phrase.length * 1000 ~/ _bytesPerSecond;
    if (silence >= pauseToCut.inMilliseconds ||
        length >= longestPhrase.inMilliseconds) {
      _endPhrase();
      return;
    }
    _maybePeek();
  }

  void _maybePeek() {
    if (_peeking || _peeksOff) return;
    final voicedMs = _voicedBytes * 1000 ~/ _bytesPerSecond;
    final lengthMs = _phrase.length * 1000 ~/ _bytesPerSecond;
    final due = _peekedAt == 0
        ? voicedMs >= firstPeek.inMilliseconds
        : lengthMs - _peekedAt >= peekEvery.inMilliseconds;
    if (!due) return;
    _peekedAt = lengthMs;
    _peeking = true;
    final number = _phraseNo;
    final wav = wavFrom(_phrase.toBytes());
    transcribe(wav, _context(), true)
        .then((words) {
          if (_closed || number != _phraseNo) return;
          _partial = words.trim();
          onText(_committed, _partial);
        })
        .catchError((Object _) {
          // Busy engine: stop early looks, keep whole phrases.
          _peeksOff = true;
        })
        .whenComplete(() => _peeking = false);
  }

  void _endPhrase() {
    final bytes = _phrase.takeBytes();
    _speaking = false;
    _phraseNo++;
    // Too short or almost no voice: a cough or a click.
    final voicedMs = _voicedBytes * 1000 ~/ _bytesPerSecond;
    _voicedBytes = 0;
    if (voicedMs < 250) {
      _partial = '';
      onText(_committed, _partial);
      return;
    }
    final wav = wavFrom(bytes);
    final heard = _withRetry(() => transcribe(wav, _context(), false));
    // Words land in the order they were said, even if answers come back mixed.
    final landed = _order = _order.then((_) async {
      String words;
      try {
        words = await heard;
      } catch (_) {
        onTrouble();
        return;
      }
      if (words.trim().isEmpty) return;
      _committed = DictationCommands.apply(_committed, words);
      _partial = '';
      onText(_committed, _partial);
    });
    _pending.add(landed);
  }

  Future<String> _withRetry(Future<String> Function() call) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await call();
      } catch (_) {
        if (attempt >= 2) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 700 * (attempt + 1)));
      }
    }
  }

  String _context() {
    final all = '$before $_committed'.trim();
    return all.length > 300 ? all.substring(all.length - 300) : all;
  }

  /// ✓: the last phrase is written too, then everything is in.
  Future<String> finish() async {
    if (_closed) return _committed;
    // Not awaited: some microphones only finish cancelling once stopped.
    unawaited(_sub?.cancel());
    _sub = null;
    await audio.stop();
    if (_speaking && _phrase.length > 0) _endPhrase();
    _closed = true;
    await Future.wait(_pending)
        .timeout(const Duration(seconds: 20), onTimeout: () => const []);
    return _committed;
  }

  /// ✕: drop everything.
  Future<void> cancel() async {
    _closed = true;
    await _sub?.cancel();
    _sub = null;
    await audio.stop();
  }

  static double _rms(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    var sum = 0.0;
    final samples = bytes.length ~/ 2;
    if (samples == 0) return 0;
    for (var i = 0; i < samples; i++) {
      final value = data.getInt16(i * 2, Endian.little) / 32768;
      sum += value * value;
    }
    return math.sqrt(sum / samples);
  }

  /// 16 kHz mono 16-bit PCM in a WAV wrapper.
  static Uint8List wavFrom(Uint8List pcm) {
    final header = ByteData(44);
    void text(int at, String value) {
      for (var i = 0; i < value.length; i++) {
        header.setUint8(at + i, value.codeUnitAt(i));
      }
    }

    text(0, 'RIFF');
    header.setUint32(4, 36 + pcm.length, Endian.little);
    text(8, 'WAVE');
    text(12, 'fmt ');
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, 1, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, _bytesPerSecond, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    text(36, 'data');
    header.setUint32(40, pcm.length, Endian.little);
    return (BytesBuilder(copy: false)
          ..add(header.buffer.asUint8List())
          ..add(pcm))
        .toBytes();
  }
}
