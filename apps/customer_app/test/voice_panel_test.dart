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
      await tester.enterText(find.byType(TextField), 'مسودة لم أرسلها');
      await tester.tap(find.byTooltip('المحادثة الصوتية'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byTooltip('اضغط للتكلم أو مقاطعة الرد'));
      await tester.pump();
      device.result!('سؤال بالصوت', true);
      await tester.pump();
      await tester.pump();
      expect(api.sentKeys, hasLength(1));
      expect(device.spoken, isEmpty);
      await tester.tap(find.byTooltip('إغلاق'));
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
  for (final language in ['ar', 'en']) {
    testWidgets(
      'device voice fits small $language screens without opening microphone',
      (tester) async {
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
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  height: 340,
                  child: VoiceCallScreen(session: session),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.textContaining(language == 'ar' ? 'جاهز' : 'Ready'),
          findsOneWidget,
        );
        expect(device.initializations, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        session.dispose();
      },
    );
  }
}
