import 'package:chatflex_customer/src/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('opens the Arabic ChatFlex home screen', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: ChatFlexApp()));
    await tester.pumpAndSettle();

    expect(find.text('كيف نقدر نساعدك؟'), findsOneWidget);
    expect(find.text('اكتب رسالتك...'), findsOneWidget);
    expect(find.text('أنشئ موظفًا ذكيًا'), findsNothing);
    await tester.enterText(find.byType(TextField), 'أهلًا');
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(find.text('أهلًا'), findsOneWidget);
  });

  testWidgets('voice opens as a panel above the conversation', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: ChatFlexApp()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('المحادثة الصوتية'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('ChatFlex Live'), findsOneWidget);
    expect(
      find.text('معاينة للحركة فقط · الصوت المباشر غير متصل بعد'),
      findsOneWidget,
    );
    expect(find.text('كيف نقدر نساعدك؟'), findsOneWidget);
  });
}
