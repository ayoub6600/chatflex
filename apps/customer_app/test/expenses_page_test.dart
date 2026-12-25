import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/expenses/expenses_page.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _ExpensesApi extends ChatFlexApiClient {
  _ExpensesApi() : super(baseUrl: 'https://example.test');

  final expensesList = <Map<String, dynamic>>[];
  int? budget;
  final saved = <String>[];

  Map<String, dynamic> _month() {
    final total = expensesList.fold<int>(
      0,
      (s, e) => s + (e['amount_milli'] as int),
    );
    return {
      'month': '2026-12',
      'is_current': true,
      'total_milli': total,
      'count': expensesList.length,
      'budget_milli': budget,
      'left_milli': budget == null ? null : budget! - total,
      'per_day_left_milli': budget == null ? null : (budget! - total) ~/ 10,
      'projected_milli': null,
      'status': budget == null ? 'none' : 'ok',
      'suggested_budget_milli': 900000,
      'previous_total_milli': 0,
      'categories': [
        if (total > 0) {'code': 'food', 'total_milli': total, 'percent': 100},
      ],
      'days': List.filled(31, 0),
      'expenses': expensesList,
    };
  }

  @override
  Future<Map<String, dynamic>> expenses({String? month}) async => _month();

  @override
  Future<Map<String, dynamic>> addReceipt(Uint8List photo) async {
    final e = {
      'id': 1,
      'spent_on': '2026-12-19',
      'merchant': 'سوق الفرجاني',
      'category': 'food',
      'amount_milli': 37500,
      'original_milli': null,
      'original_currency': null,
      'items': [
        {'name': 'حليب', 'price_milli': 6500},
      ],
      'note': null,
      'source': 'receipt',
    };
    expensesList.add(e);
    return e;
  }

  @override
  Future<Map<String, dynamic>> saveExpense({
    int? id,
    String? amount,
    String? category,
    String? merchant,
    String? note,
    String? spentOn,
  }) async {
    saved.add('$id:$amount:$category');
    return {};
  }

  @override
  Future<Map<String, dynamic>> setExpenseBudget(String amount) async {
    budget = (double.parse(amount) * 1000).round();
    return _month();
  }
}

void main() {
  testWidgets('snap a receipt, see it in dinars, set a budget', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final api = _ExpensesApi();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: ExpensesPage(api: api, pickPhoto: (_) async => Uint8List(4)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('مصاريفي'), findsOneWidget);
    expect(find.textContaining('نقترحلك ميزانية 900'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('expenses-snap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('expenses-camera')));
    await tester.pumpAndSettle();

    // The read receipt opens for checking; saving keeps the fixed amount.
    expect(find.textContaining('قريناها'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('expense-amount')), '38');
    // Typing scrolls back to the field; wait for it before going to the button.
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('expense-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('expense-save')));
    await tester.pumpAndSettle();
    expect(api.saved, ['1:38:food']);
    expect(find.text('سوق الفرجاني'), findsOneWidget);
    expect(find.text('37.5 د.ل'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('expenses-set-budget')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('expenses-budget-field')),
      '1000',
    );
    await tester.tap(find.byKey(const ValueKey('expenses-budget-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('باقيلك 962.5 د.ل من 1000'), findsOneWidget);
  });

  test('dinars formatting', () {
    expect(dinars(37500), '37.5');
    expect(dinars(250000), '250');
    expect(dinars(-1250), '-1.25');
  });
}
