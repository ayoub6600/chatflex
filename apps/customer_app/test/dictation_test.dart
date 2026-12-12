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
}
