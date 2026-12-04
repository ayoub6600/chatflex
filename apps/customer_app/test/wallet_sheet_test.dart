import 'package:chatflex_customer/src/features/usage/card_payment.dart';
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

  testWidgets('paying by card picks a plan, opens the bank page and waits', (
    tester,
  ) async {
    final opened = <Uri>[];
    final started = <String>[];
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
            cardPayment: CardPayment(
              available: () async => true,
              plans: () async => [
                {
                  'code': 'monthly',
                  'name_ar': 'الباقة الشهرية',
                  'name_en': 'Monthly',
                  'price_minor': 16500,
                  'message_units': 600,
                  'voice_minutes': 60,
                  'period_days': 30,
                },
              ],
              start: (plan) async {
                started.add(plan);
                return {
                  'id': 'p1',
                  'payment_url': 'https://pay.example.test/p1',
                };
              },
              status: (_) async => {'status': 'paid'},
              open: (url) async {
                opened.add(url);
                return true;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('wallet-pay-card')));
    await tester.pumpAndSettle();
    expect(find.text('16.5 د.ل'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pay-plan-monthly')));
    await tester.pump();
    await tester.pump();
    expect(started, ['monthly']);
    expect(opened.single.toString(), 'https://pay.example.test/p1');
    expect(find.byKey(const ValueKey('card-payment-waiting')), findsOneWidget);
    await tester.tap(find.text('تحقّق مجددًا'));
    await tester.pump();
    await tester.pump();
    expect(find.text('تم الدفع، وباقتك تفعّلت.'), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();
  });
}
