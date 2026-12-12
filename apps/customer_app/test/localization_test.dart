import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/app.dart';
import 'package:chatflex_customer/src/features/auth/auth_screen.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'switches the customer UI without changing conversation content',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const ProviderScope(child: ChatFlexApp()));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('composer')),
        'My company · شركتي',
      );
      await tester.tap(find.byTooltip('إرسال'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('الإعدادات'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('اللغة'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is CheckedPopupMenuItem<String> && widget.value == 'en',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('My company · شركتي'), findsWidgets);
      expect(find.textContaining('The octopus is busy'), findsOneWidget);
      await tester.tapAt(const Offset(720, 20));
      await tester.pumpAndSettle();
      expect(find.text('New conversation'), findsWidgets);
      expect(
        Directionality.of(
          tester.element(find.byKey(const ValueKey('composer'))),
        ),
        TextDirection.ltr,
      );
      expect(
        (await SharedPreferences.getInstance()).getString(
          'chatflex_customer_language',
        ),
        'en',
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const ProviderScope(child: ChatFlexApp()));
      await tester.pumpAndSettle();
      expect(find.text('How can we help?'), findsOneWidget);
      final sendPosition = tester.getCenter(find.byTooltip('Send'));
      final attachmentPosition = tester.getCenter(
        find.byTooltip('Add attachment'),
      );
      final composerBounds = tester.getRect(
        find
            .ancestor(of: find.byTooltip('Send'), matching: find.byType(Row))
            .first,
      );
      expect(sendPosition.dx, greaterThan(composerBounds.right - 50));
      expect(attachmentPosition.dx, lessThan(composerBounds.left + 50));
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Language'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is CheckedPopupMenuItem<String> && widget.value == 'ar',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('كيف نقدر نساعدك؟'), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.text('كيف نقدر نساعدك؟'))),
        TextDirection.rtl,
      );
    },
  );

  testWidgets('English registration validates and fits a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: AuthScreen(
          api: ChatFlexApiClient(baseUrl: 'https://example.test'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Create a new account'));
    await tester.tap(find.text('Create a new account'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.widgetWithText(FilledButton, 'Create account'),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your name'), findsOneWidget);
    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(find.text('Check your password'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('English guest must sign in before microphone access', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'chatflex_customer_language': 'en',
    });
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ProviderScope(child: ChatFlexApp()));
    await tester.pumpAndSettle();
    expect(find.text('How can we help?'), findsOneWidget);
    await tester.tap(find.byTooltip('Voice conversation'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AuthScreen), findsOneWidget);
    expect(find.text('Listening to you'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
