import 'package:chatflex_customer/src/features/usage/usage_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart:async';

void main() {
  testWidgets('shows measured usage while keeping the plan limit unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UsageSheet(
            usage: Future.value({
              'completed_replies': 3,
              'measured_replies': 1,
              'input_tokens': 12,
              'output_tokens': 8,
            }),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('20'), findsOneWidget);
    expect(find.text('غير متاح بعد'), findsOneWidget);
    expect(find.textContaining('من 1 ردود فقط'), findsOneWidget);
  });

  testWidgets('refresh recovers from a failed usage request', (tester) async {
    final initial = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UsageSheet(
            usage: initial.future,
            reload: () async => {
              'completed_replies': 2,
              'measured_replies': 0,
              'input_tokens': null,
              'output_tokens': null,
            },
          ),
        ),
      ),
    );
    initial.completeError(Exception('offline'));
    await tester.pump();
    expect(find.textContaining('تعذّر تحميل الاستخدام'), findsOneWidget);
    await tester.tap(find.byTooltip('تحديث الاستخدام'));
    await tester.pumpAndSettle();
    expect(find.textContaining('تعذّر تحميل الاستخدام'), findsNothing);
    expect(find.text('2'), findsWidgets);
  });
}
