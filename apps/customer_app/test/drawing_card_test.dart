import 'dart:async';

import 'package:chatflex_customer/src/features/chat/drawing_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('dragging on the snake board does not scroll the chat', (
    tester,
  ) async {
    final never = Completer<String>();
    final controller = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: controller,
            children: [
              const SizedBox(height: 100),
              DrawingCard(draw: () => never.future, onDone: (_) {}),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    );
    final board = find.byType(CustomPaint).first;
    // A slow drag upward, then to the left, without lifting the finger.
    final gesture = await tester.startGesture(tester.getCenter(board));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, -4));
      await tester.pump(const Duration(milliseconds: 20));
    }
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(-4, 0));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.offset, 0);
    await tester.pumpWidget(const SizedBox());
  });
}
