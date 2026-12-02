import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget screen, {String locale = 'en'}) => MaterialApp(
  locale: Locale(locale),
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  localizationsDelegates: const [
    ChatFlexLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  theme: ChatFlexTheme.light(),
  home: screen,
);

void main() {
  testWidgets(
    'recovery validates email and disables submission until the request finishes',
    (tester) async {
      final pending = Completer<AccountActionIssue?>();
      final requests = <(String, String)>[];
      await tester.pumpWidget(
        _app(
          PasswordRecoveryScreen(
            requestLink: (email, locale) {
              requests.add((email, locale));
              return pending.future;
            },
          ),
        ),
      );
      await tester.tap(find.text('Send reset link'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid email address'), findsOneWidget);
      expect(requests, isEmpty);
      await tester.enterText(find.byType(TextFormField), 'owner@example.test');
      await tester.tap(find.text('Send reset link'));
      await tester.pump();
      expect(requests, [('owner@example.test', 'en')]);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      pending.complete(null);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('If this email has an account'),
        findsOneWidget,
      );
      expect(find.byType(TextFormField), findsNothing);
    },
  );

  for (final locale in ['ar', 'en']) {
    testWidgets(
      'unavailable delivery is an error rather than a success in $locale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          _app(
            PasswordRecoveryScreen(
              initialEmail: 'owner@example.test',
              requestLink: (_, _) async => AccountActionIssue.unavailable,
            ),
            locale: locale,
          ),
        );
        final button = find.byType(FilledButton);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            locale == 'ar' ? 'غير متاحة حاليًا' : 'currently unavailable',
          ),
          findsOneWidget,
        );
        expect(find.byType(TextFormField), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'reset validates matching passwords and never displays the proof token',
    (tester) async {
      final requests = <(String, String, String)>[];
      await tester.pumpWidget(
        _app(
          PasswordRecoveryScreen(
            isReset: true,
            initialEmail: 'owner@example.test',
            resetToken: 'secret-reset-proof',
            requestLink: (_, _) async => null,
            resetPassword: (email, token, password) async {
              requests.add((email, token, password));
              return null;
            },
          ),
        ),
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'new-password-long',
      );
      await tester.enterText(find.byType(TextFormField).at(2), 'wrong');
      await tester.ensureVisible(find.text('Save new password'));
      await tester.tap(find.text('Save new password'));
      await tester.pumpAndSettle();
      expect(find.text('Passwords do not match'), findsOneWidget);
      expect(requests, isEmpty);
      await tester.enterText(
        find.byType(TextFormField).at(2),
        'new-password-long',
      );
      await tester.tap(find.text('Save new password'));
      await tester.pumpAndSettle();
      expect(requests.single, (
        'owner@example.test',
        'secret-reset-proof',
        'new-password-long',
      ));
      expect(find.textContaining('previous sessions ended'), findsOneWidget);
      expect(find.text('secret-reset-proof'), findsNothing);
      expect(find.byType(TextFormField), findsNothing);
    },
  );

  testWidgets(
    'verification waits for an explicit tap and shows an expired link error',
    (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        _app(
          EmailVerificationScreen(
            verify: () async {
              calls++;
              return AccountActionIssue.invalidLink;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, 0);
      await tester.tap(find.widgetWithText(FilledButton, 'Verify email'));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(
        find.text('This link is invalid or expired. Request a new link.'),
        findsOneWidget,
      );
      expect(find.textContaining('Your email is verified'), findsNothing);
    },
  );
}
