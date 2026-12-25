import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:async/async.dart';
import 'package:chatflex_customer/src/features/voice/live/call_audio.dart';
import 'package:chatflex_customer/src/features/voice/live/live_call.dart';
import 'package:chatflex_customer/src/features/voice/live/live_protocol.dart';
import 'package:chatflex_customer/src/features/voice/live/translate_language.dart';
import 'package:chatflex_customer/src/features/voice/live/live_call_screen.dart';
import 'package:chatflex_customer/src/features/voice/live/voice_choice.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _Api extends ChatFlexApiClient {
  _Api() : super(baseUrl: 'https://example.test');

  int? endedId;
  final remembered = <String>[];

  @override
  Future<void> rememberInLiveCall(int sessionId, String text) async =>
      remembered.add(text);

  int? endedSeconds;
  List<Map<String, String>> transcript = const [];

  String? translated;
  String? mode;
  final tools = <List<Object?>>[];
  final resumed = <String>[];

  @override
  Future<Map<String, dynamic>> liveTool(
    int sessionId,
    String name,
    Map<String, dynamic> args, {
    String heard = '',
    bool canLocate = false,
  }) async {
    tools.add([name, args, heard]);
    return {
      'placed': true,
      'show': {'icon': 'done', 'title': 'تم الطلب ✅', 'state': 'done'},
    };
  }

  @override
  Future<Map<String, dynamic>> resumeLiveCall(
    int sessionId,
    String handle,
  ) async {
    resumed.add(handle);
    return {
      'token': 'auth_tokens/two',
      'ws_url': 'wss://live.example/ws',
      'setup': {'model': 'models/gemini-3.8-live'},
    };
  }

  @override
  Future<Map<String, dynamic>> startLiveCall({
    String? voice,
    String? translate,
    String? mode,
  }) async => {
    'translate': translated = translate,
    'mode': this.mode = mode,
    'session_id': 7,
    'token': 'auth_tokens/one',
    'ws_url': 'wss://live.example/ws',
    'setup': {
      'model': 'models/gemini-3.8-live',
      'outputAudioTranscription': <String, dynamic>{},
    },
    'max_seconds': 600,
  };

  Map<String, Object?> callUsage = const {};

  @override
  Future<void> endLiveCall(
    int sessionId, {
    required int seconds,
    List<Map<String, String>> transcript = const [],
    Map<String, Object?> usage = const {},
  }) async {
    callUsage = usage;
    endedId = sessionId;
    endedSeconds = seconds;
    this.transcript = transcript;
  }
}

class _Audio implements CallAudioPort {
  final mic = StreamController<Object?>.broadcast();
  final played = <Uint8List>[];
  int flushes = 0;
  bool stopped = false;

  @override
  Stream<Object?> get events => mic.stream;
  @override
  Future<void> start({required bool speaker}) async {}
  @override
  Future<void> play(Uint8List pcm24k) async => played.add(pcm24k);
  @override
  Future<void> flush() async => flushes++;
  final speakerCalls = <bool>[];
  @override
  Future<void> setSpeaker(bool on) async => speakerCalls.add(on);
  @override
  Future<void> stop() async => stopped = true;
}

class _Socket extends StreamChannelMixin<dynamic> implements WebSocketChannel {
  _Socket(this._local);
  final StreamChannel<dynamic> _local;
  @override
  Stream<dynamic> get stream => _local.stream;
  @override
  WebSocketSink get sink => _Sink(_local.sink);
  @override
  Future<void> get ready async {}
  @override
  String? get protocol => null;
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
}

class _Sink extends DelegatingStreamSink<dynamic> implements WebSocketSink {
  _Sink(super.sink);
  @override
  Future<void> close([int? closeCode, String? closeReason]) => super.close();
}

void main() {
  test('frames parse audio, transcripts and interruptions', () {
    final audio = base64Encode([1, 0, 2, 0]);
    final event = parseLiveFrame(
      utf8.encode(
        jsonEncode({
          'serverContent': {
            'interrupted': true,
            'inputTranscription': {'text': 'سلام'},
            'modelTurn': {
              'parts': [
                {
                  'inlineData': {'data': audio},
                },
              ],
            },
          },
        }),
      ),
    )!;
    expect(event.interrupted, isTrue);
    expect(event.inputText, 'سلام');
    expect(event.audio.single, [1, 0, 2, 0]);
    expect(parseLiveFrame('not json'), isNull);
    expect(
      liveSocketUri('wss://x.test/ws', 'auth_tokens/a b').toString(),
      'wss://x.test/ws?access_token=auth_tokens%2Fa+b',
    );
    final lines = <LiveLine>[];
    addTranscript(lines, 'model', 'أهلا ');
    addTranscript(lines, 'model', 'كيف حالك؟');
    addTranscript(lines, 'user', ' باهي');
    expect(lines.map((line) => line.text), ['أهلا كيف حالك؟', 'باهي']);
  });

  test('the mouth follows the loudness of the voice', () {
    Uint8List tone(int amplitude, int samples) {
      final data = ByteData(samples * 2);
      for (var i = 0; i < samples; i++) {
        data.setInt16(i * 2, i.isEven ? amplitude : -amplitude, Endian.little);
      }
      return data.buffer.asUint8List();
    }

    // 20 ms of silence, then 20 ms loud, at 24 kHz.
    final pcm = Uint8List.fromList([...tone(0, 480), ...tone(16000, 480)]);
    final levels = pcmLevels(pcm);
    expect(levels, hasLength(2));
    expect(levels[0], 0);
    expect(levels[1], 1);
    expect(pcmLevels(tone(2000, 480)).single, inExclusiveRange(0, 1));
    expect(pcmLevels(Uint8List(0)), isEmpty);
  });

  test(
    'a call sends the locked setup, greets first, streams and reports',
    () async {
      final api = _Api();
      final audio = _Audio();
      final controller = StreamChannelController<dynamic>();
      final sent = <Map<String, dynamic>>[];
      controller.foreign.stream.listen(
        (message) =>
            sent.add(jsonDecode(message as String) as Map<String, dynamic>),
      );
      Uri? opened;
      final call = LiveCall(
        api: api,
        audio: audio,
        connect: (uri) {
          opened = uri;
          return _Socket(controller.local);
        },
      );

      await call.start();
      expect(opened!.queryParameters['access_token'], 'auth_tokens/one');
      await pumpEventQueue();
      expect(sent.first['setup']['model'], 'models/gemini-3.8-live');

      // Mic frames wait until Google says the setup is done.
      audio.mic.add(Uint8List.fromList([9, 9]));
      await pumpEventQueue();
      expect(sent, hasLength(1));

      controller.foreign.sink.add(jsonEncode({'setupComplete': {}}));
      await pumpEventQueue();
      expect(call.state, LiveCallState.talking);
      expect(
        sent[1]['clientContent']['turns'][0]['parts'][0]['text'],
        LiveCall.opening,
      );

      // iOS dropped the loudspeaker by itself: it goes back on.
      audio.mic.add({'type': 'route', 'speaker': false});
      await pumpEventQueue();
      expect(audio.speakerCalls, [true]);

      audio.mic.add(Uint8List.fromList([1, 2]));
      await pumpEventQueue();
      expect(
        sent[2]['realtimeInput']['audio']['mimeType'],
        'audio/pcm;rate=16000',
      );

      controller.foreign.sink.add(
        jsonEncode({
          'serverContent': {
            'outputTranscription': {'text': 'أهلا يا أيوب'},
            'modelTurn': {
              'parts': [
                {
                  'inlineData': {
                    'data': base64Encode([5, 0]),
                  },
                },
              ],
            },
          },
        }),
      );
      await pumpEventQueue();
      expect(audio.played, hasLength(1));
      expect(call.speaking, isTrue);

      // Echo guard: while the octopus is heard, faint sound goes up as
      // silence and only a clearly louder voice cuts in.
      Uint8List tone(int amplitude) {
        final data = ByteData(640);
        for (var i = 0; i < 320; i++) {
          data.setInt16(
            i * 2,
            i.isEven ? amplitude : -amplitude,
            Endian.little,
          );
        }
        return data.buffer.asUint8List();
      }

      audio.mic.add(tone(600));
      await pumpEventQueue();
      expect(
        base64Decode(sent.last['realtimeInput']['audio']['data'] as String),
        everyElement(0),
      );
      for (var i = 0; i < 2; i++) {
        audio.mic.add(tone(9000));
      }
      await pumpEventQueue();
      expect(
        base64Decode(sent.last['realtimeInput']['audio']['data'] as String),
        tone(9000),
      );

      controller.foreign.sink.add(
        jsonEncode({
          'serverContent': {
            'interrupted': true,
            'inputTranscription': {'text': 'استنى'},
          },
        }),
      );
      await pumpEventQueue();
      expect(audio.flushes, 2);

      controller.foreign.sink.add(
        jsonEncode({
          'toolCall': {
            'functionCalls': [
              {
                'id': 'c1',
                'name': 'remember',
                'args': {'text': 'تطبيق مشوار في مصراتة'},
              },
            ],
          },
        }),
      );
      await pumpEventQueue();
      expect(api.remembered, ['تطبيق مشوار في مصراتة']);
      final answer = sent.last['toolResponse']['functionResponses'][0];
      expect(answer['id'], 'c1');
      expect(answer['response'], {'saved': true});

      // The camera: the octopus is told only once it has a picture.
      call.cameraOpened();
      await pumpEventQueue();
      expect(sent.last['clientContent'], isNull);
      call.sendFrame(Uint8List.fromList([0xFF, 0xD8, 1]));
      await pumpEventQueue();
      final frame = sent[sent.length - 2];
      expect(frame['realtimeInput']['video']['mimeType'], 'image/jpeg');
      expect(
        frame['realtimeInput']['video']['data'],
        base64Encode([0xFF, 0xD8, 1]),
      );
      expect(
        sent.last['clientContent']['turns'][0]['parts'][0]['text'],
        LiveCall.cameraNote,
      );
      // The same scene again, with nobody talking: nothing more is sent.
      final before = sent.length;
      call.sendFrame(Uint8List.fromList([0xFF, 0xD8, 2]), changed: false);
      await pumpEventQueue();
      expect(sent, hasLength(before));

      // «اقرالي»: the same scene still goes out, with the note after it.
      call.ask(LiveCall.readNote);
      call.sendFrame(Uint8List.fromList([0xFF, 0xD8, 3]), changed: false);
      await pumpEventQueue();
      expect(sent, hasLength(before + 2));
      expect(sent[sent.length - 2]['realtimeInput']['video'], isNotNull);
      expect(
        sent.last['clientContent']['turns'][0]['parts'][0]['text'],
        LiveCall.readNote,
      );

      // «خطوة بخطوة»: on, then a new picture gets a look of its own.
      call.setGuiding(true);
      expect(call.guiding, isTrue);
      call.sendFrame(Uint8List.fromList([0xFF, 0xD8, 4]));
      await pumpEventQueue();
      expect(
        sent.last['clientContent']['turns'][0]['parts'][0]['text'],
        LiveCall.guideStartNote,
      );
      call.setGuiding(false);
      await pumpEventQueue();
      expect(
        sent.last['clientContent']['turns'][0]['parts'][0]['text'],
        LiveCall.guideStopNote,
      );

      call.toggleMute();
      audio.mic.add(Uint8List.fromList([3, 4]));
      await pumpEventQueue();
      expect(sent.last['realtimeInput']['audioStreamEnd'], isTrue);

      await call.hangUp();
      expect(call.state, LiveCallState.ended);
      expect(audio.stopped, isTrue);
      expect(api.endedId, 7);
      expect(api.callUsage['muted'], isTrue);
      expect(api.callUsage['audio_chunks'], isA<int>());
      expect(api.transcript, [
        {'role': 'model', 'text': 'أهلا يا أيوب'},
        {'role': 'user', 'text': 'استنى'},
      ]);
      call.dispose();
    },
  );

  test('octopus eyes: watches new pictures by itself and its chosen silence '
      'is never heard', () async {
    final api = _Api();
    final audio = _Audio();
    final controller = StreamChannelController<dynamic>();
    final sent = <Map<String, dynamic>>[];
    controller.foreign.stream.listen(
      (message) =>
          sent.add(jsonDecode(message as String) as Map<String, dynamic>),
    );
    final call = LiveCall(
      api: api,
      audio: audio,
      connect: (_) => _Socket(controller.local),
    );
    String? note(Map<String, dynamic> m) =>
        m['clientContent']?['turns'][0]['parts'][0]['text'] as String?;
    Map<String, dynamic> voice(List<int> pcm) => {
      'serverContent': {
        'modelTurn': {
          'parts': [
            {
              'inlineData': {'data': base64Encode(pcm)},
            },
          ],
        },
      },
    };

    await call.start();
    controller.foreign.sink.add(jsonEncode({'setupComplete': {}}));
    await pumpEventQueue();

    // On: the first picture carries the note that it is watching now.
    call.setEyes(true);
    expect(call.eyes, isTrue);
    call.sendFrame(Uint8List.fromList([0xFF, 0xD8, 1]));
    await pumpEventQueue();
    expect(note(sent.last), LiveCall.eyesStartNote);

    // A new scene soon after: no second look yet, so it never chatters.
    var before = sent.length;
    call.sendFrame(Uint8List.fromList([0xFF, 0xD8, 2]));
    await pumpEventQueue();
    expect(sent, hasLength(before + 1));
    expect(sent.last['realtimeInput']['video'], isNotNull);

    // Once the gap has passed, a new scene gets a look of its own.
    call.eyesEvery = Duration.zero;
    call.sendFrame(Uint8List.fromList([0xFF, 0xD8, 3]));
    await pumpEventQueue();
    expect(note(sent.last), LiveCall.eyesWatchNote);
    // The same scene again: nothing to look at.
    before = sent.length;
    call.sendFrame(Uint8List.fromList([0xFF, 0xD8, 4]), changed: false);
    await pumpEventQueue();
    expect(sent, hasLength(before));

    // It says «باهي» then picks silence: cut off, and the rest of that turn
    // is dropped until the turn ends.
    controller.foreign.sink.add(jsonEncode(voice([1, 0])));
    await pumpEventQueue();
    expect(audio.played, hasLength(1));
    final flushes = audio.flushes;
    controller.foreign.sink.add(
      jsonEncode({
        'toolCall': {
          'functionCalls': [
            {'id': 'q1', 'name': 'stay_quiet'},
          ],
        },
      }),
    );
    await pumpEventQueue();
    expect(audio.flushes, flushes + 1);
    expect(call.speaking, isFalse);
    final answer = sent.last['toolResponse']['functionResponses'][0];
    expect(answer['response']['scheduling'], 'SILENT');
    controller.foreign.sink.add(jsonEncode(voice([2, 0])));
    await pumpEventQueue();
    expect(audio.played, hasLength(1));
    controller.foreign.sink.add(
      jsonEncode({
        'serverContent': {'turnComplete': true},
      }),
    );
    controller.foreign.sink.add(jsonEncode(voice([3, 0])));
    await pumpEventQueue();
    expect(audio.played, hasLength(2));

    call.setEyes(false);
    await pumpEventQueue();
    expect(note(sent.last), LiveCall.eyesStopNote);
    await call.hangUp();
    expect(api.callUsage['hushed'], 1);
    call.dispose();
  });

  test(
    'interpreter mode asks for the language and opens as a translator',
    () async {
      final api = _Api();
      final audio = _Audio();
      final controller = StreamChannelController<dynamic>();
      final sent = <Map<String, dynamic>>[];
      controller.foreign.stream.listen(
        (message) =>
            sent.add(jsonDecode(message as String) as Map<String, dynamic>),
      );
      final turkish = translateLanguageByCode('tr')!;
      final call = LiveCall(
        api: api,
        audio: audio,
        translate: turkish,
        connect: (_) => _Socket(controller.local),
      );

      await call.start();
      expect(api.translated, 'tr');
      controller.foreign.sink.add(jsonEncode({'setupComplete': {}}));
      await pumpEventQueue();
      final opening =
          sent[1]['clientContent']['turns'][0]['parts'][0]['text'] as String;
      expect(opening, LiveCall.interpreterOpening(turkish));
      expect(opening, contains('Turkish'));
      await call.hangUp();
      expect(api.callUsage['translate'], 'tr');
      expect(translateLanguages.map((language) => language.code).toSet(), {
        'en',
        'tr',
        'it',
        'fr',
        'de',
        'es',
        'zh',
        'ru',
      });
    },
  );

  testWidgets('the interpreter screen shows both languages and goes back', (
    tester,
  ) async {
    final call = LiveCall(
      api: _Api(),
      audio: _Audio(),
      translate: translateLanguageByCode('it'),
      connect: (_) => throw StateError('not started'),
    );
    LiveRestart? result;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<LiveRestart>(
                MaterialPageRoute(
                  builder: (_) => LiveCallScreen(
                    call: call,
                    voice: liveVoices.first,
                    translate: call.translate,
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Italiano'), findsWidgets);
    expect(find.textContaining('ترجمان فوري'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('live-translate-exit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(result, isNotNull);
    expect(result!.translate, isNull);
    expect(result!.voice.id, liveVoices.first.id);
  });

  test('the octopus shows feelings, acts through the server, carries on after '
      'Google\'s 10 minutes and hangs up when told goodbye', () async {
    final api = _Api();
    final audio = _Audio();
    final sockets = <StreamChannelController<dynamic>>[];
    final sent = <List<Map<String, dynamic>>>[];
    final opened = <Uri>[];
    final call = LiveCall(
      api: api,
      audio: audio,
      drive: true,
      connect: (uri) {
        opened.add(uri);
        final controller = StreamChannelController<dynamic>();
        final mine = <Map<String, dynamic>>[];
        sent.add(mine);
        controller.foreign.stream.listen(
          (m) => mine.add(jsonDecode(m as String) as Map<String, dynamic>),
        );
        sockets.add(controller);
        return _Socket(controller.local);
      },
    );
    await call.start();
    expect(api.mode, 'drive');
    sockets[0].foreign.sink.add(jsonEncode({'setupComplete': {}}));
    sockets[0].foreign.sink.add(
      jsonEncode({
        'sessionResumptionUpdate': {'newHandle': 'h-1', 'resumable': true},
        'serverContent': {
          'inputTranscription': {'text': 'ايه أكد'},
        },
      }),
    );
    await pumpEventQueue();

    // Its face follows the feeling, and the model isn't made to talk.
    sockets[0].foreign.sink.add(
      jsonEncode({
        'toolCall': {
          'functionCalls': [
            {
              'id': 'f1',
              'name': 'show_feeling',
              'args': {'feeling': 'laughing'},
            },
            {
              'id': 'o1',
              'name': 'confirm_order',
              'args': {'quote_id': 5},
            },
          ],
        },
      }),
    );
    await pumpEventQueue();
    expect(call.feeling, OctopusFeeling.laughing);
    final answers = [
      for (final m in sent[0])
        if (m['toolResponse'] != null)
          m['toolResponse']['functionResponses'][0],
    ];
    expect(answers[0]['response']['scheduling'], 'SILENT');
    // Server tools carry the person's last words for the yes-check, and
    // the card shows on the call screen (not sent back to the model).
    expect(api.tools.single, [
      'confirm_order',
      {'quote_id': 5},
      'ايه أكد',
    ]);
    expect(answers[1]['response'], {'placed': true});
    expect(call.task!.title, 'تم الطلب ✅');

    // Google says the connection will close: the call moves on.
    sockets[0].foreign.sink.add(
      jsonEncode({
        'goAway': {'timeLeft': '5s'},
      }),
    );
    await pumpEventQueue();
    expect(api.resumed, ['h-1']);
    expect(opened.last.queryParameters['access_token'], 'auth_tokens/two');
    expect(sent[1].first['setup'], isNotNull);
    sockets[1].foreign.sink.add(jsonEncode({'setupComplete': {}}));
    await pumpEventQueue();
    expect(call.state, LiveCallState.talking);
    // No second greeting on the new connection.
    expect(sent[1].where((m) => m['clientContent'] != null), isEmpty);

    // «سكّر»: it ends the call after the goodbye.
    sockets[1].foreign.sink.add(
      jsonEncode({
        'toolCall': {
          'functionCalls': [
            {'id': 'e1', 'name': 'end_call'},
          ],
        },
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    expect(call.state, LiveCallState.ended);
    expect(api.callUsage['resumed'], 1);
    expect(api.callUsage['drive'], isTrue);
    call.dispose();
  });

  testWidgets('driving mode: big hang-up, no camera, the task card, and '
      'every face of the octopus draws', (tester) async {
    final call = LiveCall(
      api: _Api(),
      audio: _Audio(),
      drive: true,
      connect: (_) => throw StateError('not started'),
    );
    call.task = const LiveTask(
      icon: 'taxi',
      title: 'تاكسيستا — 15 د.ل',
      subtitle: 'من البيت للسبيطار',
      state: 'waiting',
    );
    LiveRestart? result;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<LiveRestart>(
                MaterialPageRoute(
                  builder: (_) => LiveCallScreen(
                    call: call,
                    voice: liveVoices.first,
                    drive: true,
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('في السيارة · كله بالصوت'), findsOneWidget);
    expect(find.byKey(const ValueKey('live-camera-button')), findsNothing);
    expect(find.byKey(const ValueKey('live-task')), findsOneWidget);
    expect(find.textContaining('قول «ايه»'), findsOneWidget);
    for (final feeling in OctopusFeeling.values) {
      call.feeling = feeling;
      call.notifyListeners();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byKey(const ValueKey('live-drive')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(result!.drive, isFalse);
  });
}
