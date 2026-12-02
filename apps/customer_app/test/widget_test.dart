import 'package:chatflex_customer/src/app.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('opens the Arabic ChatFlex home screen', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: ChatFlexApp()));
    await tester.pumpAndSettle();

    expect(find.text('كيف نقدر نساعدك؟'), findsOneWidget);
    expect(find.text('اكتب رسالة'), findsOneWidget);

    await tester.drag(find.byType(Scrollable).first, const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(find.text('أنشئ موظفًا ذكيًا'), findsOneWidget);
  });
}
