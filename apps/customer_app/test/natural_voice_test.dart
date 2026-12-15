import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:chatflex_customer/src/features/voice/natural_voice.dart';
import 'package:chatflex_customer/src/features/voice/speech_buffer.dart';
import 'package:chatflex_customer/src/features/voice/speech_buffer_io.dart'
    as io;
import 'package:chatflex_customer/src/features/voice/voice_session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'voice_session_test.dart' show FakeVoiceDevice, flush;

class FakeSpeechPlayback implements SpeechPlayback {
  int plays = 0;
  int stops = 0;
  void Function()? started;
  Completer<void>? playing;
  @override
  Future<void> play(Uint8List audio, void Function() onStarted) async {
    plays++;
    started = onStarted;
    await playing?.future;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> dispose() => stop();

  @override
  double get mouth => .5;
}

Uint8List wav(List<int> samples, {int rate = 1000}) {
  final data = ByteData(44 + samples.length * 2);
  void text(int at, String value) {
    for (var i = 0; i < value.length; i++) {
      data.setUint8(at + i, value.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(44 + i * 2, samples[i], Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  test('the first sentence is found only once the model moved past it', () {
    expect(firstSpokenSentence('باهي، توّا نشوفلك'), isNull);
    expect(firstSpokenSentence('باهي، توّا نشوفلك.'), isNull);
    expect(
      firstSpokenSentence('باهي، توّا نشوفلك. الطلب'),
      'باهي، توّا نشوفلك.',
    );
    expect(firstSpokenSentence('باهي. توّا نشوفلك'), isNull);
    expect(firstSpokenSentence('السعر 12.5 دينار؟ تبي'), 'السعر 12.5 دينار؟');
  });

  test('the opening sentence plays first, then only the rest', () async {
    final playback = FakeSpeechPlayback();
    final calls = <String>[];
    final voice = NaturalVoice(
      recognizer: FakeVoiceDevice(),
      render: () async {
        calls.add('full');
        return Uint8List(44);
      },
      preview: (sentence) async {
        calls.add('preview:$sentence');
        return Uint8List(44);
      },
      renderRest: (after) async {
        calls.add('rest:$after');
        return Uint8List(44);
      },
      playback: playback,
    );
    var started = 0;
    expect(voice.startEarly('باهي، توّا نشوفلك.', () => started++), isTrue);
    await flush();
    expect(playback.plays, 1);
    playback.started!();
    expect(started, 1);
    await voice.speakAfterEarly(
      'باهي، توّا نشوفلك. الطلب بيوصلك.',
      'ar',
      () {},
    );
    expect(playback.plays, 2);
    expect(calls, ['preview:باهي، توّا نشوفلك.', 'rest:باهي، توّا نشوفلك.']);
  });

  test('stopping during the opening sentence plays nothing more', () async {
    final playback = FakeSpeechPlayback()..playing = Completer<void>();
    final voice = NaturalVoice(
      recognizer: FakeVoiceDevice(),
      render: () async => Uint8List(44),
      preview: (_) async => Uint8List(44),
      renderRest: (_) async => Uint8List(44),
      playback: playback,
    );
    voice.startEarly('باهي، توّا نشوفلك.', () {});
    await flush();
    final rest = voice.speakAfterEarly('باهي، توّا نشوفلك. بعدين', 'ar', () {});
    await voice.stopSpeaking();
    playback.playing!.complete();
    await rest;
    expect(playback.plays, 1);
  });

  test(
    'a late cloud render cannot play after the voice panel is stopped',
    () async {
      final audio = Completer<Uint8List>();
      final playback = FakeSpeechPlayback();
      final recognizer = FakeVoiceDevice();
      final voice = NaturalVoice(
        recognizer: recognizer,
        render: () => audio.future,
        playback: playback,
      );
      final speaking = voice.speak('reply', 'ar', () => fail('must not start'));
      await voice.stopSpeaking();
      audio.complete(Uint8List(44));
      await speaking;
      expect(playback.plays, 0);
      expect(recognizer.spoken, isEmpty);
      await voice.dispose();
    },
  );

  test('retrying only audio does not submit another question or use system synthesis', () async {
    var sends = 0;
    var renders = 0;
    final recognizer = FakeVoiceDevice();
    final playback = FakeSpeechPlayback()..playing = Completer<void>();
    final voice = NaturalVoice(
      recognizer: recognizer,
      playback: playback,
      render: () async {
        renders++;
        if (renders == 1) throw StateError('lost HTTP response');
        return Uint8List(44);
      },
    );
    final session = VoiceSession(
      device: voice,
      canSend: () => true,
      send: (_) async {
        sends++;
        return 'رد محفوظ';
      },
    );
    await session.start('ar');
    recognizer.result!('سؤال', true);
    await flush();
    expect(session.problem, VoiceProblem.playback);
    expect(session.reply, 'رد محفوظ');
    final retry = session.retryPlayback();
    await flush();
    expect(sends, 1);
    expect(renders, 2);
    expect(session.phase, VoicePhase.thinking);
    playback.started!();
    expect(session.phase, VoicePhase.speaking);
    playback.playing!.complete();
    await retry;
    // Hands-free: after the reply it listens again.
    expect(session.phase, VoicePhase.listening);
    expect(recognizer.spoken, isEmpty);
    session.dispose();
    await voice.dispose();
  });

  test(
    'a buffer prepared after stop is cleared without creating a native player',
    () async {
      final prepared = Completer<PreparedSpeechAudio>();
      var cleared = false;
      final playback = NaturalSpeechPlayback(prepare: (_) => prepared.future);
      final playing = playback.play(Uint8List(44), () => fail('must not play'));
      await playback.stop();
      prepared.complete(
        PreparedSpeechAudio(BytesSource(Uint8List(44)), () async {
          cleared = true;
        }),
      );
      await playing;
      expect(cleared, isTrue);
      await playback.dispose();
    },
  );

  test('private native audio files are removed idempotently without touching other files', () async {
    final temp = await Directory.systemTemp.createTemp('chatflex-audio-test-');
    addTearDown(() => temp.delete(recursive: true));
    final userFile = File('${temp.path}/user-document.txt');
    await userFile.writeAsString('Keep this document');
    final audio = await io.prepareSpeechAudio(
      Uint8List.fromList([1, 2, 3]),
      tempDirectory: temp,
    );
    final source = audio.source as DeviceFileSource;
    expect(await File(source.path).readAsBytes(), [1, 2, 3]);
    await Future.wait([audio.clear(), audio.clear()]);
    expect(await File(source.path).exists(), isFalse);
    expect(await userFile.readAsString(), 'Keep this document');
  });

  test('the mouth follows the loudness of the voice', () {
    // 20 ms steps at 1000 Hz = 20 samples each: silent, loud, quiet.
    final levels = speechEnvelope(
      wav([
        ...List.filled(20, 0),
        ...List.filled(20, 20000),
        ...List.filled(20, 5000),
      ]),
    );
    expect(levels, hasLength(3));
    expect(levels[0], 0);
    expect(levels[1], 1);
    expect(levels[2], greaterThan(0));
    expect(levels[2], lessThan(1));
    expect(speechEnvelope(Uint8List(10)), isEmpty);
  });

  test(
    'a failed natural render falls back to the phone voice, not silence',
    () async {
      final recognizer = FakeVoiceDevice();
      final fallback = FakeVoiceDevice();
      final playback = FakeSpeechPlayback();
      final voice = NaturalVoice(
        recognizer: recognizer,
        fallback: fallback,
        playback: playback,
        render: () async => throw StateError('daily limit'),
        greetingAudio: () async => wav([0, 1, 2]),
      );
      await voice.speak('رد', 'ar', () {});
      expect(fallback.spoken, ['رد']);
      expect(playback.plays, 0);
      await voice.speakGreeting('أهلا', 'ar', () {});
      expect(playback.plays, 1);
      expect(fallback.spoken, ['رد']);
      await voice.dispose();
    },
  );
}
