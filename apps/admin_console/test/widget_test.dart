import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';

import 'package:chatflex_admin/main.dart';

void main() {
  testWidgets('opens the ChatFlex owner dashboard', (tester) async {
    await tester.pumpWidget(const ChatFlexAdminApp());
    await tester.pumpAndSettle();

    expect(find.text('لوحة المالك'), findsOneWidget);
    expect(find.text('نظرة عامة'), findsOneWidget);

    await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('كتالوج الموديلات'), findsOneWidget);
  });
}
