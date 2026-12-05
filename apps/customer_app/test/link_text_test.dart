import 'package:chatflex_customer/src/features/chat/message_bubble.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sources show their title and open their link', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LinkText(
            'الدولار توا ثمنية 👌\n\n🌐 من الويب:\n• [libyaobserver.ly](https://vertexaisearch.cloud.google.com/x)',
            open: opened.add,
          ),
        ),
      ),
    );
    final rich = tester.widget<RichText>(find.byType(RichText));
    final plain = rich.text.toPlainText();
    expect(plain, contains('libyaobserver.ly'));
    expect(plain, isNot(contains('vertexaisearch')));
    TextSpan? link;
    rich.text.visitChildren((span) {
      if (span is TextSpan && span.text == 'libyaobserver.ly') link = span;
      return link == null;
    });
    (link!.recognizer! as TapGestureRecognizer).onTap!();
    expect(opened.single.host, 'vertexaisearch.cloud.google.com');
  });

  testWidgets('plain text stays plain', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: LinkText('هلا بيك'))),
    );
    expect(find.text('هلا بيك'), findsOneWidget);
  });

  testWidgets('a shown picture appears with the octopus, not as text', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            fromUser: false,
            text: 'هذي لبدة 😍\n\n![Leptis Magna](https://upload.wikimedia.org/l.jpg)',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('shown-picture')), findsOneWidget);
    expect(find.text('Leptis Magna'), findsOneWidget);
    expect(find.textContaining('upload.wikimedia'), findsNothing);
    expect(find.byType(OctopusCharacter), findsOneWidget);
  });
}
