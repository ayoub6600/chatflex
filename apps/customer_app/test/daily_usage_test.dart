import 'package:chatflex_customer/src/features/usage/usage_sheet.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'the ring shows daily attempts separately from weekly replies and tokens',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: ChatFlexLocalizations.supportedLocales,
          localizationsDelegates: const [
            ChatFlexLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: UsageSheet(
              usage: Future.value({
                'completed_replies': 1,
                'measured_replies': 0,
                'input_tokens': null,
                'output_tokens': null,
                'daily_requests': {
                  'applies': true,
                  'used': 2,
                  'limit': 5,
                  'timezone': 'UTC',
                },
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2/5'), findsOneWidget);
      expect(find.text('Attempts today: 2 of 5'), findsOneWidget);
      expect(
        tester
            .widget<CircularProgressIndicator>(
              find.byType(CircularProgressIndicator),
            )
            .value,
        .4,
      );
      expect(find.text('Saved replies this week'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
