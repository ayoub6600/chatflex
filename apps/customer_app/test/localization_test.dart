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
      await tester.enterText(find.byType(TextField), 'My company · شركتي');
      await tester.tap(find.byTooltip('إرسال'));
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
      expect(find.textContaining('This is a local preview.'), findsOneWidget);
      expect(find.text('Search conversations'), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.text('Search conversations'))),
        TextDirection.ltr,
      );
      expect(
        (await SharedPreferences.getInstance()).getString(
          'chatflex_customer_language',
        ),
        'en',
      );
      await tester.tap(find.text('Usage'));
      await tester.pumpAndSettle();
      expect(find.text('Your usage'), findsOneWidget);
      expect(find.text('Sign in to view your usage.'), findsOneWidget);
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

  testWidgets(
    'English mobile home and voice preview fit with readable states',
    (tester) async {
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
      expect(find.text('Listening to you'), findsOneWidget);
      expect(
        find.text('Preview only · Voice is not connected'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Mute'));
      await tester.pump();
      expect(find.text('Muted · Preview'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
