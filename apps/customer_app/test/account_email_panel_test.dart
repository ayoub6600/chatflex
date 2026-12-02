import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/auth/account_email_panel.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _AccountApi extends ChatFlexApiClient {
  _AccountApi() : super(baseUrl: 'https://api.example.test');
  int requests = 0;
  @override
  Future<AccountActionIssue?> resendVerification(String locale) async {
    requests++;
    return AccountActionIssue.unavailable;
  }

  @override
  Future<Map<String, dynamic>> currentUser() async => {
    'name': 'Owner',
    'email': 'owner@example.test',
    'email_verified_at': '2026-12-02T12:00:00Z',
  };
}

void main() {
  testWidgets(
    'account status refreshes from the server and never claims unavailable mail was sent',
    (tester) async {
      final api = _AccountApi();
      Map<String, dynamic>? updated;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: ChatFlexLocalizations.supportedLocales,
          localizationsDelegates: const [
            ChatFlexLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: AccountEmailPanel(
              api: api,
              user: const {
                'name': 'Owner',
                'email': 'owner@example.test',
                'email_verified_at': null,
              },
              onUpdated: (user) => updated = user,
            ),
          ),
        ),
      );
      expect(find.text('Email not verified yet'), findsOneWidget);
      await tester.tap(find.text('Send verification link'));
      await tester.pumpAndSettle();
      expect(api.requests, 1);
      expect(find.textContaining('currently unavailable'), findsOneWidget);
      expect(find.textContaining('Verification requested.'), findsNothing);
      await tester.tap(find.text('Refresh account status'));
      await tester.pumpAndSettle();
      expect(find.text('Email verified'), findsOneWidget);
      expect(updated?['email_verified_at'], isNotNull);
      expect(find.text('Send verification link'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
