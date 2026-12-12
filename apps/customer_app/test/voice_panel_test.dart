import 'package:chatflex_customer/src/features/voice/voice_call_screen.dart';
import 'package:chatflex_customer/src/features/voice/voice_session.dart';
import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'voice_session_test.dart' show FakeVoiceDevice;
import 'chat_reliability_test.dart' show FakeChatApi;

void main() {
  testWidgets(
    'voice failures use the same safe chat retry key and preserve a typed draft',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      final api = FakeChatApi()..failFirstSend = true;
      final device = FakeVoiceDevice();
      await tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(api: api, voiceDevice: device),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('composer')),
        'مسودة لم أرسلها',
      );
      await tester.tap(find.byTooltip('المحادثة الصوتية'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      // Greeting done → it listens on its own, no tap needed.
      await tester.pump();
      await tester.pump();
      device.result!('سؤال بالصوت', true);
      await tester.pump();
      await tester.pump();
      expect(api.sentKeys, hasLength(1));
      expect(device.spoken, isEmpty);
      await tester.tap(find.byTooltip('إغلاق').first);
      await tester.pumpAndSettle();
      expect(find.text('سؤال بالصوت'), findsOneWidget);
      expect(find.text('مسودة لم أرسلها'), findsOneWidget);
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pumpAndSettle();
      expect(api.sentKeys, hasLength(2));
      expect(api.sentKeys[0], api.sentKeys[1]);
      expect(find.text('وصل الرد التجريبي'), findsOneWidget);
      expect(
        device.spoken,
        isEmpty,
      ); // A late retry does not restart a closed voice panel.
    },
  );
  testWidgets('used-up free voice time offers the plans', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    final api = FakeChatApi()..voiceLimit = true;
    final device = FakeVoiceDevice();
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(api: api, voiceDevice: device),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('المحادثة الصوتية'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();
    device.result!('سؤال بالصوت', true);
    await tester.pump();
    await tester.pump();
    expect(
      find.text(
        'خلص وقتك للمحادثة الصوتية. اشترك أو جدّد باقتك باش تكمل تتكلم معاي.',
      ),
      findsWidgets,
    );
    expect(device.spoken, isEmpty);
    await tester.tap(find.byKey(const ValueKey('voice-see-plans')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('voice-see-plans')), findsNothing);
    expect(api.sentKeys, hasLength(1));
  });
  for (final language in ['ar', 'en']) {
    testWidgets('voice mode fits small $language screens with large text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final device = FakeVoiceDevice();
      final session = VoiceSession(
        device: device,
        canSend: () => true,
        send: (_) async => 'reply',
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          supportedLocales: ChatFlexLocalizations.supportedLocales,
          localizationsDelegates: const [
            ChatFlexLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.6)),
            child: child!,
          ),
          // With the "standard voice" notice too, the tallest layout.
          home: VoiceCallScreen(session: session, reducedVoice: true),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
      // Without a greeting it goes straight to listening.
      expect(
        find.textContaining(language == 'ar' ? 'نسمع' : 'Listening'),
        findsOneWidget,
      );
      expect(device.initializations, greaterThanOrEqualTo(1));
      expect(
        find.byKey(const ValueKey('voice-reduced-notice')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      session.dispose();
    });
  }
}
