import 'package:chatflex_admin/session/admin_api.dart';
import 'package:chatflex_admin/session/billing_panel.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _BillingApi extends AdminApi {
  final plans = <BillingPlan>[];
  final saved = <Map<String, dynamic>>[];
  final grants = <String>[];
  final rates = <String>[];
  final margins = <String>[];
  var refreshes = 0;
  Map<String, dynamic>? rate;

  @override
  Future<Map<String, dynamic>?> exchangeRate() async => rate;

  @override
  Future<int> setExchangeRate(String value) async {
    rates.add(value);
    final shown = value.replaceFirst(RegExp(r'\.?0+$'), '');
    rate = {'rate': shown, 'market': shown, 'margin': '0', 'source': 'manual'};
    return plans.length;
  }

  @override
  Future<int> setRateMargin(String value) async {
    margins.add(value);
    return plans.length;
  }

  @override
  Future<Map<String, dynamic>?> refreshExchangeRate() async {
    refreshes++;
    rate = {
      'rate': '11.3',
      'market': '11.05',
      'margin': '0.25',
      'source': 'telegram',
      'source_ref': 'dollar_ly/20',
    };
    return rate;
  }

  @override
  Future<List<BillingPlan>> billingPlans() async => List.of(plans);

  @override
  Future<({int unused, int redeemed})> cardCounts() async =>
      (unused: 2, redeemed: 1);

  @override
  Future<BillingPlan> savePlan(Map<String, dynamic> plan, {int? id}) async {
    saved.add(plan);
    final created = BillingPlan(
      id: plans.length + 1,
      code: plan['code'] as String,
      nameAr: plan['name_ar'] as String,
      nameEn: plan['name_en'] as String,
      priceMinor: plan['price_minor'] as int,
      minorUnit: 1000,
      periodDays: plan['period_days'] as int,
      messageUnits: plan['message_units'] as int,
      active: plan['active'] as bool,
    );
    plans.add(created);
    return created;
  }

  @override
  Future<List<String>> generateCards({
    required int planId,
    required int count,
    required String batch,
  }) async => List.generate(count, (index) => '1111-2222-3333-000$index');

  @override
  Future<bool> grantPlan({
    required String email,
    required int planId,
    required String reference,
  }) async {
    grants.add(email);
    return email == 'known@example.test';
  }
}

Widget _app(_BillingApi api, String locale) => MaterialApp(
  locale: Locale(locale),
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  localizationsDelegates: const [
    ChatFlexLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  theme: ChatFlexTheme.light(),
  home: Scaffold(body: BillingPanel(api: api)),
);

void main() {
  test('dinar prices convert to dirhams and back', () {
    expect(priceToMinor('15'), 15000);
    expect(priceToMinor('٧٫٥'), 7500);
    expect(priceToMinor('0.125'), 125);
    expect(priceToMinor('1.2345'), isNull);
    expect(priceToMinor('abc'), isNull);
    const plan = BillingPlan(
      id: 1,
      code: 'x',
      nameAr: 'x',
      nameEn: 'x',
      priceMinor: 7500,
      minorUnit: 1000,
      periodDays: 30,
      messageUnits: 10,
      active: true,
    );
    expect(plan.price, '7.5');
  });

  testWidgets('owner adds a plan in Arabic, generates cards and grants', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _BillingApi();
    await tester.pumpWidget(_app(api, 'ar'));
    await tester.pumpAndSettle();
    expect(find.text('ما فيش باقات لحد توا. زيد أول وحدة.'), findsOneWidget);

    await tester.tap(find.text('زيد باقة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('plan-code')), 'monthly');
    await tester.enterText(
      find.byKey(const ValueKey('plan-name-ar')),
      'الشهرية',
    );
    await tester.enterText(
      find.byKey(const ValueKey('plan-name-en')),
      'Monthly',
    );
    await tester.enterText(find.byKey(const ValueKey('plan-price')), '١٥');
    await tester.enterText(find.byKey(const ValueKey('plan-messages')), '100');
    await tester.tap(find.text('احفظ الباقة'));
    await tester.pumpAndSettle();
    expect(api.saved.single['price_minor'], 15000);
    expect(api.saved.single['active'], isFalse);
    expect(find.text('15 د.ل · 30 يوم · 100 رسالة'), findsOneWidget);
    expect(find.text('2 غير مستعمل · 1 مستعمل'), findsOneWidget);

    await tester.tap(find.text('ولّد كروت'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('card-batch')), 'shop-1');
    await tester.enterText(find.byKey(const ValueKey('card-count')), '2');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'ولّد كروت'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('تولّد 2 كرت. انسخهم توا، ما يظهروش مرة ثانية.'),
      findsOneWidget,
    );
    expect(find.textContaining('1111-2222-3333-0001'), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('فعّل باقة لزبون'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('grant-email')),
      'nobody@example.test',
    );
    await tester.enterText(
      find.byKey(const ValueKey('grant-reference')),
      'moamalat-1',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'فعّل باقة لزبون'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ما فيش حساب بالإيميل هذا.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('dollar prices convert to cents', () {
    expect(usdToCents('1.5'), 150);
    expect(usdToCents('٢'), 200);
    expect(usdToCents('0.005'), isNull);
    expect(usdToCents('0'), isNull);
  });

  testWidgets('owner sets the dollar rate in Arabic', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _BillingApi();
    await tester.pumpWidget(_app(api, 'ar'));
    await tester.pumpAndSettle();
    expect(find.text('سعر الدولار مش محطوط لسه'), findsOneWidget);

    await tester.tap(find.text('غيّر السعر'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('exchange-rate-field')),
      '٠٫٥',
    );
    await tester.tap(find.text('احفظ السعر'));
    await tester.pumpAndSettle();
    expect(api.rates, isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey('exchange-rate-field')),
      '١١٫٢٥',
    );
    await tester.tap(find.text('احفظ السعر'));
    await tester.pumpAndSettle();
    expect(api.rates.single, '11.250');
    expect(find.text('سعر الدولار: 11.25 د.ل'), findsOneWidget);

    await tester.tap(find.text('الهامش'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('margin-field')), '٠٫٢٥');
    await tester.tap(find.text('احفظ الهامش'));
    await tester.pumpAndSettle();
    expect(api.margins.single, '0.250');

    await tester.tap(find.text('حدّث توا'));
    await tester.pumpAndSettle();
    expect(api.refreshes, 1);
    expect(find.text('سعر الدولار: 11.3 د.ل'), findsOneWidget);
    expect(
      find.textContaining('من تليجرام @dollar_ly · السوق 11.05 + الهامش 0.25'),
      findsOneWidget,
    );
  });
}
