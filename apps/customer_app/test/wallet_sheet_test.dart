import 'package:chatflex_customer/src/features/usage/wallet_sheet.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the wallet shows the plan, the recharge button and plans', (
    tester,
  ) async {
    var plansOpened = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(
          body: WalletSheet(
            wallet: () async => {
              'units_remaining': 0,
              'subscriptions': const [],
            },
            redeem: (_) async => null,
            onPlans: () => plansOpened = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('محفظتك'), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet-recharge')), findsOneWidget);
    expect(find.text('اشحن بكرت'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('wallet-see-plans')));
    expect(plansOpened, isTrue);
  });
}
