import 'package:chatflex_customer/src/features/usage/usage_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
