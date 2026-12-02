import 'package:flutter_test/flutter_test.dart';

import 'package:chatflex_admin/main.dart';

void main() {
  testWidgets('opens the ChatFlex owner dashboard', (tester) async {
    await tester.pumpWidget(const ChatFlexAdminApp());
    await tester.pumpAndSettle();

    expect(find.text('أهلًا بك في لوحة ChatFlex'), findsOneWidget);
    expect(find.text('نظرة عامة'), findsOneWidget);

    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();
    expect(find.text('الموديلات'), findsOneWidget);
  });
}
