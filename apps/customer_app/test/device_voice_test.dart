import 'dart:async';

import 'package:chatflex_customer/src/features/voice/device_voice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the phone voice plays on the speaker even when the iPhone is on silent',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final calls = <MethodCall>[];
      const channel = MethodChannel('flutter_tts');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return switch (call.method) {
              'getLanguages' => ['ar-SA', 'en-US'],
              'getVoices' => [
                {'name': 'Maged', 'locale': 'ar-SA', 'quality': 'default'},
                {'name': 'Laila', 'locale': 'ar-SA', 'quality': 'enhanced'},
              ],
              _ => 1,
            };
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      await DeviceVoice.instance.speak('أهلا', 'ar', () {});
      // The playAndRecord + defaultToSpeaker category itself is only sent on
      // a real iPhone (the plugin checks dart:io), so check the shared session.
      expect(
        calls
            .firstWhere((call) => call.method == 'setSharedInstance')
            .arguments,
        isTrue,
      );
      final voice = calls.lastWhere((call) => call.method == 'setVoice');
      expect((voice.arguments as Map)['name'], 'Laila');
      expect(calls.last.method, 'speak');
    },
  );

  test('stopping during language lookup never starts late audio', () async {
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
    final playback = DeviceVoice.instance.speak('late', 'en', () {});
    await Future<void>.delayed(Duration.zero);
    await DeviceVoice.instance.stopSpeaking();
    languages.complete(['en-US']);
    await playback;
    expect(calls, contains('stop'));
    expect(calls, isNot(contains('speak')));
  });
}
