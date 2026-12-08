import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:async/async.dart';
import 'package:chatflex_customer/src/features/voice/live/call_audio.dart';
import 'package:chatflex_customer/src/features/voice/live/live_call.dart';
import 'package:chatflex_customer/src/features/voice/live/live_protocol.dart';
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

  @override
  Future<Map<String, dynamic>> startLiveCall({String? voice}) async => {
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
  test('greeting uses only the local hour without inventing a backstory', () {
    expect(
      LiveCall.openingAt(DateTime(2026, 12, 8, 8)),
      contains('صباح الخير'),
    );
    expect(
      LiveCall.openingAt(DateTime(2026, 12, 8, 19)),
      contains('مسا الخير'),
    );
    expect(LiveCall.openingAt(DateTime(2026, 12, 8, 1)), contains('هلا بيك'));
  });

  test('a short question sends the new scene before its audio', () async {
    var now = DateTime(2026, 12, 8, 8);
    final audio = _Audio();
    final controller = StreamChannelController<dynamic>();
    final sent = <Map<String, dynamic>>[];
    controller.foreign.stream.listen(
      (event) => sent.add(jsonDecode(event as String) as Map<String, dynamic>),
    );
    final call = LiveCall(
      api: _Api(),
      audio: audio,
      connect: (_) => _Socket(controller.local),
      now: () => now,
    );
    await call.start();
    controller.foreign.sink.add('{"setupComplete":{}}');
    await pumpEventQueue();

    final tone = ByteData(640);
    for (var i = 0; i < 320; i++) {
      tone.setInt16(i * 2, i.isEven ? 9000 : -9000, Endian.little);
    }
    void capture(
      int n, {
      bool changed = true,
      DateTime? at,
      LiveVisualSource source = LiveVisualSource.camera,
    }) {
      call.sendFrame(
        Uint8List.fromList([0xff, 0xd8, n]),
        source: source,
        capturedAt: at ?? now,
        changed: changed,
      );
    }

    List<dynamic> video() => [
      for (final item in sent)
        if ((item['realtimeInput'] as Map?)?['video'] case final Map video)
          video['data'],
    ];

    call.cameraOpened();
    capture(1);
    await pumpEventQueue();
    expect(video(), [
      base64Encode([0xff, 0xd8, 1]),
    ]);
    now = now.add(const Duration(milliseconds: 1100));
    capture(
      2,
      changed: false,
    ); // B appears but the greedy fingerprint misses it.
    await pumpEventQueue();
    expect(video(), hasLength(1));
    audio.mic.add(tone.buffer.asUint8List()); // A short spoken question.
    await pumpEventQueue();
    expect(
      sent[sent.length - 2]['realtimeInput']['video']['data'],
      base64Encode([0xff, 0xd8, 2]),
    );
    expect(sent.last['realtimeInput']['audio'], isA<Map>());

    // A late encoder result cannot replace a current frame or re-open
    // a camera; screen frames likewise cannot cross visual sources.
    now = now.add(const Duration(seconds: 2));
    call.cameraLensChanged();
    capture(3, at: now.subtract(const Duration(seconds: 3)));
    capture(4, source: LiveVisualSource.screen);
    await pumpEventQueue();
    expect(video(), hasLength(2));
    capture(5);
    await pumpEventQueue();
    expect(video().last, base64Encode([0xff, 0xd8, 5]));
    call.visualClosed(LiveVisualSource.camera);
    now = now.add(const Duration(seconds: 2));
    capture(6);
    audio.mic.add(tone.buffer.asUint8List());
    await pumpEventQueue();
    expect(video(), hasLength(3));
    await call.hangUp();
    call.dispose();
    await audio.mic.close();
  });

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
      final fixedNow = DateTime.now();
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
        LiveCall.openingAt(fixedNow),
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
      call.sendFrame(
        Uint8List.fromList([0xFF, 0xD8, 1]),
        source: LiveVisualSource.camera,
        capturedAt: DateTime.now(),
      );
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
      call.sendFrame(
        Uint8List.fromList([0xFF, 0xD8, 2]),
        changed: false,
        source: LiveVisualSource.camera,
        capturedAt: DateTime.now(),
      );
      await pumpEventQueue();
      expect(sent, hasLength(before));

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
}
