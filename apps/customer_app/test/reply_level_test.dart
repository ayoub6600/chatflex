import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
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

  Future<void> send(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const ValueKey('composer')), text);
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
  }

  testWidgets('auto is the default and sends no level', (tester) async {
    final api = await open(tester);
    expect(find.byKey(const ValueKey('persona-button')), findsNothing);
    await send(tester, 'سلام');
    expect(api.levels, [null]);
  });

  testWidgets('picking fast from the model menu is sent along', (tester) async {
    final api = await open(tester);
    await tester.tap(find.byKey(const ValueKey('level-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('level-smart')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('level-fast')));
    await tester.pumpAndSettle();
    expect(find.text('سريع'), findsOneWidget);
    await send(tester, 'شن الجو؟');
    expect(api.levels, ['fast']);
  });

  testWidgets('smart without a plan explains it is for subscribers', (
    tester,
  ) async {
    final api = await open(tester);
    await tester.tap(find.byKey(const ValueKey('level-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('level-smart')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('لين تشترك'), findsOneWidget);
    await send(tester, 'فسرلي');
    expect(api.levels, ['smart']);
  });
}
