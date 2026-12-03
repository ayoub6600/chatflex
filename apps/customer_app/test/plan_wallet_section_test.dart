import 'package:chatflex_customer/src/features/usage/plan_wallet_section.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {String locale = 'ar'}) => MaterialApp(
  locale: Locale(locale),
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  localizationsDelegates: const [
    ChatFlexLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

Map<String, dynamic> _wallet(int units) => {
  'enforced': false,
  'units_remaining': units,
  'subscriptions': [
    {
      'id': 1,
      'plan_code': 'monthly',
      'name_ar': 'الباقة الشهرية',
      'name_en': 'Monthly',
      'ends_at': '2027-01-02T00:00:00+00:00',
      'units_granted': 100,
      'units_remaining': units,
    },
  ],
};

void main() {
  testWidgets('a valid card in Arabic digits activates the plan', (
    tester,
  ) async {
    final codes = <String>[];
    await tester.pumpWidget(
      _app(
        PlanWalletSection(
          load: () async => {
            'enforced': false,
            'units_remaining': 0,
            'subscriptions': <Object>[],
          },
          redeem: (code) async {
            codes.add(code);
            return _wallet(100);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('ما عندكش باقة مفعّلة. اشحن بكرت باش تبدأ.'),
      findsOneWidget,
    );

    await tester.tap(find.text('اشحن بكرت'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('card-code')), '١٢٣٤');
    await tester.tap(find.widgetWithText(FilledButton, 'اشحن'));
    await tester.pumpAndSettle();
    expect(find.text('رقم الكرت غلط أو مستعمل قبل.'), findsOneWidget);
    expect(codes, isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey('card-code')),
      '١٢٣٤-5678-9012-3456',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'اشحن'));
    await tester.pumpAndSettle();
    expect(codes.single, '1234567890123456');
    expect(find.text('تم الشحن، وباقتك تفعّلت.'), findsOneWidget);
    expect(find.text('باقي 100 رسالة'), findsOneWidget);
    expect(find.text('الباقة الشهرية'), findsOneWidget);
  });

  testWidgets('a used card shows an error in English', (tester) async {
    await tester.pumpWidget(
      _app(
        PlanWalletSection(
          load: () async => _wallet(3),
          redeem: (_) async => null,
        ),
        locale: 'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('3 messages left'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    await tester.tap(find.text('Recharge with a card'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('card-code')),
      '1234567890123456',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Apply card'));
    await tester.pumpAndSettle();
    expect(
      find.text('This card number is not valid or was already used.'),
      findsOneWidget,
    );
  });
}
