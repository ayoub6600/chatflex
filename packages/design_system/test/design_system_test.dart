import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders the ChatFlex brand mark in both themes', (tester) async {
    for (final theme in [ChatFlexTheme.light(), ChatFlexTheme.dark()]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(body: ChatFlexMark()),
        ),
      );
      expect(find.bySemanticsLabel('ChatFlex'), findsOneWidget);
    }
  });
}
