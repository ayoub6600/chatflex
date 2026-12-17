import 'dart:async';
import 'dart:typed_data';

import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:chatflex_customer/src/features/chat/dictation_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_reliability_test.dart' show FakeChatApi;
import 'voice_session_test.dart' show FakeVoiceDevice;

class FakeMic implements DictationAudio {
  StreamController<Uint8List>? controller;
  int starts = 0;
  int stops = 0;

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<Stream<Uint8List>> start() async {
    starts++;
    controller = StreamController<Uint8List>();
    return controller!.stream;
  }

  @override
  Future<void> stop() async {
    stops++;
    unawaited(controller?.close());
  }

  /// [ms] of sound: loud speech or silence, in 100 ms chunks.
  void say(int ms, {bool loud = true}) {
    for (var i = 0; i < ms ~/ 100; i++) {
      final chunk = ByteData(3200);
      for (var s = 0; s < 1600; s++) {
        chunk.setInt16(
          s * 2,
          loud ? (s.isEven ? 8000 : -8000) : 0,
          Endian.little,
        );
      }
      controller!.add(chunk.buffer.asUint8List());
    }
  }
}

class DictationApi extends FakeChatApi {
  final heard = <String>[];
  final partials = <bool>[];
  final befores = <String>[];
  final learned = <(String, String)>[];
  String? polishedFrom;

  @override
  Future<Map<String, dynamic>> dictationConfig() async => {
    'engine': 'groq',
    'polish': true,
    'seconds_left': 1800,
  };

  @override
  Future<String> dictationTranscribe(
    Uint8List wav, {
    String language = 'ar',
    String before = '',
    bool partial = false,
  }) async {
    partials.add(partial);
    befores.add(before);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    if (partial) return 'نبي نمشي';
    return heard.isEmpty ? '' : heard.removeAt(0);
  }

  @override
  Future<({String text, List<String> unsure})> dictationPolish(
    String text, {
    String phone = '',
  }) async {
    polishedFrom = text;
    return (text: 'نبّي نمشي لسوق الجمعة.\nشن رأيك؟', unsure: ['الجمعة']);
  }

  @override
  Future<void> dictationLearn(String heard, String written) async {
    learned.add((heard, written));
  }
}

void main() {
  group('spoken commands', () {
    test('marks, new lines and «امسح آخر كلمة»', () {
      expect(DictationCommands.apply('', 'السلام عليكم نقطة'), 'السلام عليكم.');
      expect(
        DictationCommands.apply('مرحبا', 'كيف حالك علامة استفهام سطر جديد'),
        'مرحبا كيف حالك؟\n',
      );
      expect(DictationCommands.apply('مرحبا؟\n', 'باهي'), 'مرحبا؟\nباهي');
      expect(
        DictationCommands.apply('', 'نبي قهوة حليب امسح آخر كلمة سادة'),
        'نبي قهوة سادة',
      );
      expect(DictationCommands.apply('', 'شن الجو فاصلة'), 'شن الجو،');
      // A word in a sentence stays a word.
      expect(
        DictationCommands.apply('', 'حطيت نقطة على الحرف'),
        'حطيت نقطة على الحرف',
      );
      expect(DictationCommands.apply('', 'تمام نقطة سطر جديد'), 'تمام.\n');
    });
  });

  testWidgets(
    'the strong engine writes each phrase as you talk, then fixes it and marks doubtful words',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      final api = DictationApi()
        ..heard.addAll(['نبي نمشي لسوق الجمعه نقطة سطر جديد', 'شن رايك']);
      final mic = FakeMic();
      final phone = FakeVoiceDevice();
      await tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(api: api, voiceDevice: phone, dictationAudio: mic),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dictation-button')));
      await tester.pump();
      await tester.pump();
      expect(mic.starts, 1);
      expect(phone.listens, 0);
      expect(find.byKey(const ValueKey('listening-wave')), findsOneWidget);
      expect(find.textContaining('High accuracy'), findsOneWidget);

      // Silence, then a long phrase: an early look shows words while talking.
      mic.say(300, loud: false);
      mic.say(1800);
      await tester.pump(const Duration(milliseconds: 50));
      expect(api.partials, [true]);
      expect(find.text('نبي نمشي'), findsOneWidget);

      // A pause ends the phrase: it is written for good, with its commands.
      mic.say(800, loud: false);
      await tester.pump(const Duration(milliseconds: 50));
      expect(api.partials.last, isFalse);
      expect(find.text('نبي نمشي لسوق الجمعه.\n'), findsOneWidget);

      mic.say(900);
      mic.say(800, loud: false);
      await tester.pump(const Duration(milliseconds: 50));
      expect(api.befores.last, contains('الجمعه'));
      expect(find.text('نبي نمشي لسوق الجمعه.\nشن رايك'), findsOneWidget);
      expect(api.sentKeys, isEmpty);

      // ✓: the fixing pass.
      await tester.tap(find.byKey(const ValueKey('dictation-done')));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(mic.stops, 1);
      expect(api.polishedFrom, 'نبي نمشي لسوق الجمعه.\nشن رايك');
      expect(find.text('نبّي نمشي لسوق الجمعة.\nشن رأيك؟'), findsOneWidget);
      expect(find.byKey(const ValueKey('listening-wave')), findsNothing);

      // The doubtful word is one tap away, and the fix teaches the dictionary.
      await tester.tap(find.byKey(const ValueKey('dictation-fix-الجمعة')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('dictation-fix-field')),
        'الجمعة الجاية',
      );
      await tester.tap(find.byKey(const ValueKey('dictation-fix-save')));
      await tester.pumpAndSettle();
      expect(
        find.text('نبّي نمشي لسوق الجمعة الجاية.\nشن رأيك؟'),
        findsOneWidget,
      );
      expect(api.learned, [('الجمعة', 'الجمعة الجاية')]);

      // «أعد»: the box goes back and it listens again.
      await tester.tap(find.byKey(const ValueKey('dictation-redo')));
      await tester.pump();
      await tester.pump();
      expect(mic.starts, 2);
      expect(find.byKey(const ValueKey('listening-wave')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('dictation-cancel')));
      await tester.pump();
    },
  );

  test('a WAV header wraps the phrase', () {
    final wav = ServerDictation.wavFrom(Uint8List(32000));
    final data = ByteData.sublistView(wav);
    expect(wav.length, 32044);
    expect(data.getUint32(24, Endian.little), 16000);
    expect(data.getUint32(40, Endian.little), 32000);
  });
}
