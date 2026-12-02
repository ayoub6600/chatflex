import 'package:chatflex_customer/src/features/updates/app_update_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('blocks an outdated build and only offers a secure update link', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: AppUpdateGate(
            testPolicy: () async => (
              build: 1,
              policy: {'min_build': 2, 'url': 'https://example.com/update'},
            ),
            child: const Text('المحادثة'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('تحديث ضروري'), findsOneWidget);
    expect(find.text('تحديث التطبيق'), findsOneWidget);
    expect(find.text('المحادثة'), findsNothing);
  });

  testWidgets('keeps the app usable when the update check is offline', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppUpdateGate(
          testPolicy: () async => throw Exception('offline'),
          child: const Text('المحادثة'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('المحادثة'), findsOneWidget);
  });

  testWidgets('does not open an insecure configured update link', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppUpdateGate(
          testPolicy: () async =>
              (build: 1, policy: {'min_build': 2, 'url': 'http://example.com'}),
          child: const Text('المحادثة'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('تحديث التطبيق'), findsNothing);
    expect(
      find.text('رابط التحديث غير متاح حاليًا. تواصل مع الدعم.'),
      findsOneWidget,
    );
  });

  testWidgets('keeps an established requirement if the next check fails', (
    tester,
  ) async {
    var offline = false;
    await tester.pumpWidget(
      MaterialApp(
        home: AppUpdateGate(
          testPolicy: () async {
            if (offline) throw Exception('offline');
            return (
              build: 1,
              policy: {'min_build': 2, 'url': 'https://example.com'},
            );
          },
          child: const Text('المحادثة'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    offline = true;
    await tester.tap(find.text('تحقّق مجددًا'));
    await tester.pump();
    expect(find.text('تحديث ضروري'), findsOneWidget);
    expect(find.text('المحادثة'), findsNothing);
  });
}
