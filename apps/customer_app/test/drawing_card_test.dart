import 'dart:async';

import 'package:chatflex_customer/src/features/chat/drawing_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('swiping the snake board steers instead of scrolling the chat', (
    tester,
  ) async {
    final drawn = Completer<String>();
    final scroll = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: scroll,
            children: [
              const SizedBox(height: 40),
              DrawingCard(draw: () => drawn.future, onDone: (_) {}),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    );

    await tester.drag(find.byType(CustomPaint).first, const Offset(0, -120));
    await tester.pump(const Duration(milliseconds: 200));
    expect(scroll.offset, 0);
    // Finger only: no arrow buttons under the board.
    expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_left_rounded), findsNothing);
    await tester.drag(find.byType(CustomPaint).first, const Offset(120, 0));
    await tester.pump(const Duration(milliseconds: 200));

    drawn.complete('done');
    await tester.pump(const Duration(seconds: 1));
  });
}
