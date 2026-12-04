import 'package:chatflex_customer/src/features/usage/subscribe_sheet.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  localizationsDelegates: const [
    ChatFlexLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: Scaffold(body: child),
);

void main() {
  testWidgets('shows the dinar plans and the recharge card button', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SubscribeSheet(
          plans: () async => [
            {
              'code': 'weekly',
              'name_ar': 'الباقة الأسبوعية',
              'name_en': 'Weekly',
              'price_minor': 5000,
              'period_days': 7,
              'message_units': 150,
              'voice_minutes': 15,
            },
            {
              'code': 'monthly',
              'name_ar': 'الباقة الشهرية',
              'name_en': 'Monthly',
              'price_minor': 15000,
              'period_days': 30,
              'message_units': 600,
              'voice_minutes': 60,
            },
          ],
          wallet: () async => {
            'enforced': false,
            'units_remaining': 0,
            'subscriptions': <Object>[],
          },
          redeem: (_) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('خلصت رسائلك المجانية لليوم'), findsOneWidget);
    expect(find.text('الباقة الأسبوعية'), findsOneWidget);
    expect(find.text('5 د.ل'), findsOneWidget);
    expect(find.text('600 رسالة · 60 دقيقة صوت · 30 يوم'), findsOneWidget);
    expect(find.text('اشحن بكرت'), findsWidgets);
  });

  test('formats thousandths of a dinar', () {
    expect(SubscribeSheet.dinars(15000), '15');
    expect(SubscribeSheet.dinars(2500), '2.5');
    expect(SubscribeSheet.dinars(1250), '1.25');
  });
}
