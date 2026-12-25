import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_reliability_test.dart' show FakeChatApi;

void main() {
  Future<FakeChatApi> open(WidgetTester tester) async {
    FlutterSecureStorage.setMockInitialValues({});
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

  testWidgets('a visitor chats, and after four replies is offered an account', (
    tester,
  ) async {
    final api = await open(tester);
    await send(tester, 'سلام');
    expect(find.text('هلا بيك 🐙'), findsOneWidget);
    await send(tester, 'كيف حالك');
    await send(tester, 'شن تعرف');
    expect(find.byKey(const ValueKey('guest-offer')), findsNothing);
    await send(tester, 'باهي');
    expect(find.byKey(const ValueKey('guest-offer')), findsOneWidget);
    expect(find.text('ردود أذكى، ارفع ملفات وصور، وأكثر.'), findsOneWidget);
    expect(find.byKey(const ValueKey('guest-signup')), findsOneWidget);
    expect(find.byKey(const ValueKey('guest-login')), findsOneWidget);

    // They can keep chatting; the earlier lines go along for context.
    await tester.tap(find.byKey(const ValueKey('guest-continue')));
    await tester.pumpAndSettle();
    await send(tester, 'وبعدين');
    expect(api.guestHistories, [0, 2, 4, 6, 8]);
  });

  testWidgets('the plus button asks a visitor to sign in', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('إضافة مرفق'));
    await tester.pumpAndSettle();
    expect(find.text('سجّل دخولك باش تجرب الميزات المتقدمة'), findsOneWidget);
    expect(find.byKey(const ValueKey('plus-menu')), findsNothing);
  });

  testWidgets('a signed-in person gets the new plus menu', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeChatApi();
    await tester.pumpWidget(MaterialApp(home: ChatScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('إضافة مرفق'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('plus-menu')), findsOneWidget);
    // The secondary tools stay folded, and the old demo upload is gone.
    expect(find.text('الإضافات'), findsNothing);
    expect(find.text('إضافة صورة'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('plus-more')));
    await tester.pumpAndSettle();
    for (final label in ['الكاميرا', 'الصور', 'الملفات', 'الإضافات']) {
      expect(find.text(label), findsOneWidget);
    }

    // «ابحث في الويب» stays on (a chip) until it is removed.
    await tester.tap(find.byKey(const ValueKey('attach-search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-chip')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('composer')),
      'قداش الدولار؟',
    );
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(api.searches, [true]);
  });

  testWidgets('the Libyan tools can be turned off on the plugins page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeChatApi();
    await tester.pumpWidget(MaterialApp(home: ChatScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('composer')),
      'قداش الدولار؟',
    );
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(api.tools, [true]);

    await tester.tap(find.byTooltip('إضافة مرفق'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plus-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('attach-plugins')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('plugins-page')), findsOneWidget);
    expect(find.text('تاكسيستا'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('مربوط: سالم'), findsOneWidget);
    expect(find.byKey(const ValueKey('plugin-otlop-unlink')), findsOneWidget);
    expect(find.byKey(const ValueKey('plugin-taxista-link')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('plugin-libya-switch')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('composer')),
      'وكيف الطقس؟',
    );
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(api.tools, [true, false]);
  });

  testWidgets('an order from a linked app waits for the confirm tap', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeChatApi()
      ..nextQuote = {
        'id': 12,
        'app_name': 'أطلب',
        'summary': 'بيتزا من مطعم الريف',
        'lines': [
          {'title': 'بيتزا مارغريتا', 'qty': 1, 'price_minor': 25000},
        ],
        'total_minor': 30500,
        'payment': 'كاش عند الاستلام',
      };
    await tester.pumpWidget(MaterialApp(home: ChatScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('composer')),
      'اطلبلي بيتزا',
    );
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('offer-card')), findsOneWidget);
    expect(find.text('30.5 د.ل'), findsOneWidget);
    expect(api.confirmed, isEmpty);
    await tester.tap(find.byKey(const ValueKey('offer-confirm')));
    await tester.pumpAndSettle();
    expect(api.confirmed, [12]);
    expect(find.byKey(const ValueKey('offer-ordered')), findsOneWidget);
  });
}
