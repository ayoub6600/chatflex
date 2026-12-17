import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_reliability_test.dart' show FakeChatApi;
import 'voice_session_test.dart' show FakeVoiceDevice;

void main() {
  testWidgets('the mic writes what you say into the message box', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    final api = FakeChatApi();
    final device = FakeVoiceDevice();
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(api: api, voiceDevice: device),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('composer')), 'سلام');
    await tester.tap(find.byKey(const ValueKey('dictation-button')));
    await tester.pump();
    await tester.pump();
    expect(device.listens, 1);
    device.result!('شن الجو', false);
    await tester.pump();
    device.result!('شن الجو عندكم', true);
    device.done!();
    await tester.pump();
    expect(find.text('سلام شن الجو عندكم'), findsOneWidget);
    // Nothing is sent until the customer taps send.
    expect(api.sentKeys, isEmpty);
  });

  testWidgets('while talking a live wave shows; cancel restores the box', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    final device = FakeVoiceDevice();
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(api: FakeChatApi(), voiceDevice: device),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('composer')), 'سلام');
    await tester.tap(find.byKey(const ValueKey('dictation-button')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('listening-wave')), findsOneWidget);
    device.result!('شن الجو', false);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('سلام شن الجو'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dictation-cancel')));
    await tester.pump();
    expect(find.text('سلام'), findsOneWidget);
    expect(find.byKey(const ValueKey('listening-wave')), findsNothing);
    expect(find.byKey(const ValueKey('dictation-button')), findsOneWidget);
  });

  testWidgets('dictation keeps listening through pauses for up to 5 minutes', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    final device = FakeVoiceDevice();
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(api: FakeChatApi(), voiceDevice: device),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dictation-button')));
    await tester.pump();
    await tester.pump();
    expect(device.listens, 1);
    expect(device.listenedFor, const Duration(minutes: 5));
    device.result!('السلام عليكم', true);
    await tester.pump(const Duration(seconds: 40));
    // The phone gives up after a pause: dictation quietly listens again.
    device.done!();
    await tester.pump(const Duration(seconds: 1));
    expect(device.listens, 2);
    expect(find.byKey(const ValueKey('listening-wave')), findsOneWidget);
    device.result!('نبي نسأل على حاجة', false);
    await tester.pump();
    expect(find.text('السلام عليكم نبي نسأل على حاجة'), findsOneWidget);
    // After 5 minutes it closes by itself and keeps every word.
    await tester.pump(const Duration(minutes: 5));
    device.done!();
    await tester.pump(const Duration(seconds: 1));
    expect(device.listens, 2);
    expect(find.byKey(const ValueKey('listening-wave')), findsNothing);
    expect(find.text('السلام عليكم نبي نسأل على حاجة'), findsOneWidget);
  });

  testWidgets('tapping the mic again stops for good', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    final device = FakeVoiceDevice();
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(api: FakeChatApi(), voiceDevice: device),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dictation-button')));
    await tester.pump();
    await tester.pump();
    device.result!('خلاص', true);
    await tester.tap(find.byKey(const ValueKey('dictation-done')));
    await tester.pump();
    device.done!();
    await tester.pump(const Duration(seconds: 1));
    expect(device.listens, 1);
    expect(find.text('خلاص'), findsOneWidget);
    expect(find.byKey(const ValueKey('listening-wave')), findsNothing);
  });
}
