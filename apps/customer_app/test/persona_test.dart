import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:chatflex_customer/src/features/chat/starters.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_reliability_test.dart' show FakeChatApi;

void main() {
  Future<FakeChatApi> open(WidgetTester tester) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeChatApi();
    await tester.pumpWidget(MaterialApp(home: ChatScreen(api: api)));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('picking a helper changes the starters and is sent along', (
    tester,
  ) async {
    final api = await open(tester);
    expect(find.text('فهمني الكسور بطريقة ساهلة'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('persona-chip-teacher')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('فهمني الكسور بطريقة ساهلة'));
    await tester.pump();
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(api.personas, ['teacher']);
  });

  testWidgets('the normal chat sends no helper', (tester) async {
    final api = await open(tester);
    await tester.enterText(find.byType(TextField), 'سلام');
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(api.personas, [null]);
  });

  testWidgets('a template fills the message box', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('persona-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('template-1')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, libyanTemplates[1].$3);

    await tester.tap(find.byKey(const ValueKey('persona-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('persona-trader')));
    await tester.pumpAndSettle();
    expect(find.text('تاجر'), findsWidgets);
  });
}
