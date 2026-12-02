import 'dart:async';

import 'package:chatflex_customer/src/features/voice/device_voice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'native playback cancelled during language discovery cannot start later',
    () async {
      final languages = Completer<List<String>>();
      final calls = <String>[];
      const channel = MethodChannel('flutter_tts');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            if (call.method == 'getLanguages') return languages.future;
            return 1;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final device = DeviceVoice.instance;
      final playback = device.speak(
        'Late audio must not play',
        'en',
        () => fail('must not start'),
      );
      await Future<void>.delayed(Duration.zero);
      await device.stopSpeaking();
      languages.complete(['en-US']);
      await playback;
      expect(calls, contains('stop'));
      expect(calls, isNot(contains('speak')));
    },
  );
}
