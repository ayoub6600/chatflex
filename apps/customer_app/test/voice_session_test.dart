import 'dart:async';

import 'package:chatflex_customer/src/features/voice/voice_session.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeVoiceDevice implements VoiceDevice {
  int initializations = 0;
  int listens = 0;
  Duration? listenedFor;
  int cancellations = 0;
  int stops = 0;
  final spoken = <String>[];
  Future<List<String>>? initialization;
  Completer<void>? playback;
  bool failPlayback = false;
  Future<void>? cancelPending;
  void Function(String, bool)? result;
  void Function()? done;
  void Function()? error;
  void Function()? started;
  void Function(double)? level;

  @override
  Future<List<String>> initialize() {
    initializations++;
    return initialization ?? Future.value(['ar_SA', 'en_US']);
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
    listens++;
    listenedFor = listenFor;
    result = onResult;
    done = onDone;
    error = onError;
    level = onLevel;
  }

  @override
  Future<void> stopListening() async {}
  @override
  Future<void> cancelListening() async {
    cancellations++;
    await cancelPending;
  }

  @override
  Future<void> speak(
    String text,
    String language,
    void Function() onStarted,
  ) async {
    if (failPlayback) throw Exception('no installed voice');
    spoken.add(text);
    started = onStarted;
    await playback?.future;
  }

  @override
  Future<void> speakGreeting(
    String text,
    String language,
    void Function() onStarted,
  ) async {
    greetings.add(text);
    onStarted();
    await greetingPlayback?.future;
  }

  final greetings = <String>[];
  Completer<void>? greetingPlayback;

  @override
  Future<void> stopSpeaking() async {
    stops++;
  }

  @override
  double get mouth => 0;
}

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  test('all close callers await the same native cleanup', () async {
    final stopped = Completer<void>();
    final device = FakeVoiceDevice()..cancelPending = stopped.future;
    final session = VoiceSession(
      device: device,
      canSend: () => true,
      send: (_) async => 'reply',
    );
    final first = session.close();
    final second = session.close();
    expect(identical(first, second), isTrue);
    expect(device.cancellations, 1);
    stopped.complete();
    await Future.wait([first, second]);
    session.dispose();
  });
  test(
    'partial and duplicate final events cannot duplicate chat requests',
    () async {
      final device = FakeVoiceDevice()..playback = Completer<void>();
      final answer = Completer<String?>();
      final sent = <String>[];
      final session = VoiceSession(
        device: device,
        canSend: () => true,
        send: (text) {
          sent.add(text);
          return answer.future;
        },
      );
      expect(device.initializations, 0);
      expect(session.phase, VoicePhase.ready);
      await session.start('ar');
      expect(session.phase, VoicePhase.listening);
      device.result!('كم بعنا', false);
      expect(sent, isEmpty);
      device.result!('كم بعنا أمس؟', true);
      device.result!('كم بعنا أمس؟', true);
      await flush();
      expect(sent, ['كم بعنا أمس؟']);
      expect(session.phase, VoicePhase.thinking);
      answer.complete('ما عنديش بيانات منظومتك بعد.');
      await flush();
      expect(session.phase, VoicePhase.thinking);
      device.started!();
      expect(session.phase, VoicePhase.speaking);
      device.playback!.complete();
      await flush();
      await flush();
      // Hands-free: once the reply ends it listens for the next question.
      expect(session.phase, VoicePhase.listening);
      expect(device.listens, 2);
      expect(sent, ['كم بعنا أمس؟']);
      session.dispose();
    },
  );

  test(
    'closing during permission initialization prevents later microphone use',
    () async {
      final initialized = Completer<List<String>>();
      final device = FakeVoiceDevice()..initialization = initialized.future;
      final session = VoiceSession(
        device: device,
        canSend: () => true,
        send: (_) async => 'reply',
      );
      final starting = session.start('ar');
      await flush();
      await session.close();
      initialized.complete(['ar_SA']);
      await starting;
      expect(device.listens, 0);
      expect(session.phase, VoicePhase.closed);
      session.dispose();
    },
  );

  test('late reply after closing never plays audio', () async {
    final answer = Completer<String?>();
    final device = FakeVoiceDevice();
    final session = VoiceSession(
      device: device,
      canSend: () => true,
      send: (_) => answer.future,
    );
    await session.start('en');
    device.result!('Hello', true);
    await flush();
    await session.close();
    session.dispose();
    answer.complete('Saved in chat');
    await flush();
    expect(device.spoken, isEmpty);
  });

  test(
    'interrupt invalidates stale recognition and playback callbacks',
    () async {
      final device = FakeVoiceDevice();
      var sends = 0;
      final session = VoiceSession(
        device: device,
        canSend: () => true,
        send: (_) async {
          sends++;
          return 'hello';
        },
      );
      await session.start('en');
      final oldResult = device.result!;
      await session.interrupt();
      await session.start('en');
      oldResult('stale words', true);
      await flush();
      expect(sends, 0);
      expect(session.phase, VoicePhase.listening);
      final failedResult = device.result!;
      device.error!();
      await flush();
      await flush();
      failedResult('words after recognition failed', true);
      await flush();
      expect(sends, 0);
      // Silence is not an error: it quietly listens again.
      expect(session.phase, VoicePhase.listening);
      expect(device.listens, 3);
      session.dispose();
    },
  );

  test(
    'delivery uncertainty blocks new turns and leaves retry to chat',
    () async {
      final device = FakeVoiceDevice();
      var sends = 0;
      final session = VoiceSession(
        device: device,
        canSend: () => true,
        send: (_) async {
          sends++;
          return null;
        },
      );
      await session.start('ar');
      device.result!('سؤالي', true);
      await flush();
      expect(session.problem, VoiceProblem.delivery);
      expect(session.canStart, isFalse);
      await session.start('ar');
      expect(sends, 1);
      expect(device.spoken, isEmpty);
      session.dispose();
    },
  );

  test(
    'playback failure preserves the saved reply without resubmitting',
    () async {
      final device = FakeVoiceDevice()..failPlayback = true;
      var sends = 0;
      final session = VoiceSession(
        device: device,
        canSend: () => true,
        send: (_) async {
          sends++;
          return 'رد محفوظ';
        },
      );
      await session.start('ar');
      device.result!('سؤال', true);
      await flush();
      expect(session.reply, 'رد محفوظ');
      expect(session.problem, VoiceProblem.playback);
      expect(sends, 1);
      session.dispose();
    },
  );

  test(
    'unavailable locale and chat admission do not capture or send audio',
    () async {
      final device = FakeVoiceDevice()
        ..initialization = Future.value(['fr_FR']);
      final session = VoiceSession(
        device: device,
        canSend: () => true,
        send: (_) async => throw StateError('must not send'),
      );
      await session.start('ar');
      expect(session.problem, VoiceProblem.language);
      expect(device.listens, 0);
      session.dispose();
      final blocked = VoiceSession(
        device: device,
        canSend: () => false,
        send: (_) async => throw StateError('must not send'),
      );
      await blocked.start('en');
      expect(device.initializations, 1);
      blocked.dispose();
      expect(
        VoiceSession.localeFor(['ar_EG', 'ar_SA', 'ar_LY'], 'ar'),
        'ar_LY',
      );
    },
  );

  test('when the engine stops, what was heard is sent without a tap', () async {
    final device = FakeVoiceDevice();
    final sent = <String>[];
    final session = VoiceSession(
      device: device,
      canSend: () => true,
      send: (text) async {
        sent.add(text);
        return 'تم';
      },
    );
    await session.start('ar');
    device.result!('طلب جزئي', false);
    device.done!();
    await flush();
    expect(sent, ['طلب جزئي']);
    session.dispose();
  });

  test('it asks for the microphone, greets, then listens', () async {
    final device = FakeVoiceDevice()..greetingPlayback = Completer<void>();
    final session = VoiceSession(
      device: device,
      greeting: 'أهلا! أنا شات فليكس',
      canSend: () => true,
      send: (_) async => 'رد',
    );
    final begin = session.begin('ar');
    await flush();
    expect(session.phase, VoicePhase.greeting);
    expect(device.greetings, ['أهلا! أنا شات فليكس']);
    // Permission was asked before the greeting, so no prompt covers it.
    expect(device.initializations, 1);
    device.greetingPlayback!.complete();
    await begin;
    expect(device.initializations, 2);
    expect(session.phase, VoicePhase.listening);
    await session.begin('ar');
    expect(device.greetings, hasLength(1));
    session.dispose();
  });

  test('tapping while it greets cuts in and listens at once', () async {
    final device = FakeVoiceDevice()..greetingPlayback = Completer<void>();
    final session = VoiceSession(
      device: device,
      greeting: 'أهلا',
      canSend: () => true,
      send: (_) async => 'رد',
    );
    unawaited(session.begin('ar'));
    await flush();
    await session.tap();
    expect(session.phase, VoicePhase.listening);
    expect(device.stops, greaterThan(0));
    device.greetingPlayback!.complete();
    await flush();
    expect(device.listens, 1);
    session.dispose();
  });

  test(
    'long silence pauses the microphone instead of looping forever',
    () async {
      final device = FakeVoiceDevice();
      final session = VoiceSession(
        device: device,
        canSend: () => true,
        send: (_) async => 'رد',
      );
      await session.start('ar');
      for (var i = 0; i < 3; i++) {
        device.done!();
        await flush();
        await flush();
      }
      expect(session.phase, VoicePhase.paused);
      expect(device.listens, 3);
      await session.tap();
      expect(session.phase, VoicePhase.listening);
      session.dispose();
    },
  );

  test('mute turns the microphone off and back on', () async {
    final device = FakeVoiceDevice();
    final session = VoiceSession(
      device: device,
      canSend: () => true,
      send: (_) async => 'رد',
    );
    await session.start('ar');
    await session.toggleMute();
    expect(session.phase, VoicePhase.paused);
    expect(session.muted, isTrue);
    await session.toggleMute();
    expect(session.phase, VoicePhase.listening);
    expect(session.muted, isFalse);
    session.dispose();
  });

  test('used-up free voice time ends the conversation for a plan', () async {
    final device = FakeVoiceDevice();
    var sends = 0;
    final session = VoiceSession(
      device: device,
      canSend: () => true,
      send: (_) async {
        sends++;
        throw const VoiceLimitReached();
      },
    );
    await session.start('ar');
    device.result!('سؤال', true);
    await flush();
    expect(session.phase, VoicePhase.failed);
    expect(session.problem, VoiceProblem.limit);
    expect(session.canStart, isFalse);
    await session.tap();
    await session.start('ar');
    expect(sends, 1);
    expect(device.listens, 1);
    expect(device.spoken, isEmpty);
    session.dispose();
  });
}
