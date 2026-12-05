import 'dart:async';

import 'package:chatflex_customer/src/app.dart';
import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'chat_reliability_test.dart' show FakeChatApi;
import 'voice_session_test.dart' show FakeVoiceDevice;

import 'package:chatflex_customer/src/features/auth/auth_screen.dart';
import 'package:api_client/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('appearance choice is saved and restored on this device', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ProviderScope(child: ChatFlexApp()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ليلي'));
    await tester.pumpAndSettle();
    expect(
      (await SharedPreferences.getInstance()).getString('chatflex_theme_mode'),
      'dark',
    );
    expect(
      Theme.of(tester.element(find.text('ليلي'))).brightness,
      Brightness.dark,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const ProviderScope(child: ChatFlexApp()));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('الإعدادات'))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('opens the Arabic ChatFlex home screen', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: ChatFlexApp()));
    await tester.pumpAndSettle();

    expect(find.text('كيف نقدر نساعدك؟'), findsOneWidget);

    expect(find.text('اكتب رسالتك...'), findsOneWidget);
    expect(find.text('أنشئ موظفًا ذكيًا'), findsNothing);
    await tester.enterText(find.byType(TextField), 'أهلًا');
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(find.text('أهلًا'), findsOneWidget);
  });

  testWidgets(
    'shows usage as unavailable and asks a visitor to sign in for attachments',
    (tester) async {
      await tester.pumpWidget(const ProviderScope(child: ChatFlexApp()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الاستخدام'));
      await tester.pumpAndSettle();
      expect(find.text('استخدامك'), findsOneWidget);
      expect(find.text('غير متاح بعد'), findsNWidgets(2));
      expect(
        find.textContaining('لا توجد عمليات دفع متاحة الآن'),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.longPress(find.byTooltip('إضافة مرفق'));
      await tester.pumpAndSettle();
      // A visitor is asked to sign in for the advanced features.
      expect(find.text('سجّل دخولك باش تجرب الميزات المتقدمة'), findsOneWidget);
    },
  );

  testWidgets('signed-in voice mode opens with a Libyan greeting', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          api: FakeChatApi(),
          voiceDevice: FakeVoiceDevice()..greetingPlayback = Completer<void>(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('المحادثة الصوتية'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // It greets first; the microphone is only asked for after that.
    expect(find.text('شات فليكس يرحب بيك'), findsOneWidget);
    expect(find.textContaining('شات فليكس، مساعدك الذكي'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('registration rejects missing account details', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreen(
          api: ChatFlexApiClient(baseUrl: 'https://example.test'),
        ),
      ),
    );
    await tester.tap(find.text('إنشاء حساب جديد'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'إنشاء حساب'));
    await tester.pumpAndSettle();
    expect(find.text('اكتب اسمك'), findsOneWidget);
    expect(find.text('اكتب بريدًا صحيحًا'), findsOneWidget);
    expect(find.text('تحقق من كلمة المرور'), findsOneWidget);
  });

  testWidgets('desktop shows a permanent sidebar and can start a new chat', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ProviderScope(child: ChatFlexApp()));
    await tester.pumpAndSettle();

    expect(find.text('محادثاتك ستظهر هنا.'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'البحث في المحادثات'));
    await tester.pump();
    expect(
      find.text('سجّل الدخول للبحث في محادثاتك المحفوظة.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'رسالة تجريبية');
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(find.text('رسالة تجريبية'), findsWidgets);
    await tester.tap(find.widgetWithText(ListTile, 'محادثة جديدة'));
    await tester.pumpAndSettle();
    expect(find.text('كيف نقدر نساعدك؟'), findsOneWidget);
    expect(find.text('رسالة تجريبية'), findsNothing);
  });
}
