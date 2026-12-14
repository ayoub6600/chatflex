import 'package:chatflex_customer/src/features/chat/message_bubble.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: ChatFlexLocalizations.localizationsDelegates,
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  testWidgets(
    'two pictures compare side by side and the drawing note is hidden',
    (tester) async {
      await tester.pumpWidget(
        _app(
          const MessageBubble(
            fromUser: false,
            text: '• الشاشة: 6.3 مقابل 6.2\n\n![iPhone](https://a.example/1.jpg)\n\n![Galaxy](https://a.example/2.jpg)\n[[DREW:12:a phone]]',
          ),
        ),
      );
      expect(find.byKey(const ValueKey('picture-gallery')), findsOneWidget);
      expect(find.textContaining('DREW'), findsNothing);
      expect(find.text('iPhone'), findsOneWidget);
    },
  );

  testWidgets('a shop ad carries its Arabic words and a share button', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const MessageBubble(
          fromUser: false,
          text: 'جاهز\n\n![AD::تخفيضات الجمعة::20% على كل شي](https://a.example/ad.png)',
        ),
      ),
    );
    expect(find.byKey(const ValueKey('ad-picture')), findsOneWidget);
    expect(find.text('تخفيضات الجمعة'), findsOneWidget);
    expect(find.text('20% على كل شي'), findsOneWidget);
    expect(find.text('شارك الإعلان'), findsOneWidget);
  });
}
