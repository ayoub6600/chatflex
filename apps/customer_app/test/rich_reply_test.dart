import 'dart:typed_data';

import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:chatflex_customer/src/features/chat/message_bubble.dart';
import 'package:chatflex_customer/src/features/chat/rich_reply.dart';
import 'package:chatflex_customer/src/features/chat/share_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_reliability_test.dart' show FakeChatApi;

const _reply = '''هذي المقارنة:
| الباقة | السعر | الرسائل |
|---|---|---|
| الشهرية | 25 | 600 |
| بلس | 60 | 1500 |

**الخلاصة:** بلس أوفر.
```chart
{"type":"bar","title":"المصاريف","unit":"د.ل","labels":["يناير","فبراير","مارس"],"series":[{"name":"2026","values":[120,95,140]}]}
```''';

class DeepApi extends FakeChatApi {
  final deeps = <bool>[];
  final continued = <String>[];

  @override
  Future<List<Map<String, dynamic>>> sendMessage(
    int id,
    String content, {
    required String requestKey,
    bool voice = false,
    String? persona,
    String? studySubject,
    String? studyGrade,
    int? opener,
    String? level,
    bool search = false,
    Uint8List? photo,
    String photoName = 'photo.jpg',
    Uint8List? document,
    String? documentName,
    String? lens,
    bool tools = true,
    void Function(String text)? onText,
    void Function()? onThinking,
    bool deep = false,
    bool canLocate = false,
    void Function(String thoughts)? onThought,
  }) async {
    deeps.add(deep);
    if (deep) {
      onThought?.call('نفهم الطلب.\nنحسب الأرقام.');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return [
      {'id': 1, 'role': 'user', 'content': content},
      {
        'id': 2,
        'role': 'assistant',
        'content': _reply,
        'thinking': deep ? 'نفهم الطلب.\nنحسب الأرقام.' : null,
        'thinking_seconds': deep ? 12 : null,
      },
    ];
  }

  @override
  Future<int> continueSharedConversation(String token) async {
    continued.add(token);
    return 77;
  }

  @override
  Future<List<Map<String, dynamic>>> conversationMessages(int id) async => [
    {'id': 5, 'role': 'user', 'content': 'سؤال صاحبي'},
    {'id': 6, 'role': 'assistant', 'content': 'جواب'},
  ];
}

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  test('a reply is split into text, a table and a chart', () {
    final blocks = RichReply.parse(_reply);
    expect(blocks.whereType<TableBlock>().single.rows.length, 2);
    final chart = blocks.whereType<ChartBlock>().single.chart;
    expect(chart.kind, ChartKind.bar);
    expect(chart.series.single.values, [120, 95, 140]);
    expect(chart.unit, 'د.ل');
  });

  test('a chart still being written waits as a placeholder', () {
    final blocks = RichReply.parse('شوف:\n```chart\n{"type":"bar",');
    expect(blocks.last, isA<PendingChartBlock>());
  });

  test('copy and read aloud get words, not Markdown', () {
    final plain = MessageBubble.readable(_reply);
    expect(plain, contains('الشهرية | 25 | 600'));
    expect(plain, contains('📊 المصاريف'));
    expect(plain, contains('فبراير: 95 د.ل'));
    expect(plain, isNot(contains('**')));
    expect(plain, isNot(contains('```')));
  });

  testWidgets('tables and live charts are drawn, a tap shows the number', (
    tester,
  ) async {
    await _pump(tester, const RichReply(_reply));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reply-table')), findsOneWidget);
    expect(find.text('بلس'), findsOneWidget);
    expect(find.byKey(const ValueKey('live-chart')), findsOneWidget);

    // The middle third of the plot is «فبراير».
    final chart = tester.getRect(find.byType(CustomPaint).last);
    await tester.tapAt(
      Offset(chart.left + 40 + (chart.width - 46) / 2, chart.center.dy),
    );
    await tester.pumpAndSettle();
    expect(find.text('فبراير: 95 د.ل'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chart-kind-pie')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chart-tip')), findsNothing);
  });

  testWidgets('thinking folds to how long it took and opens to its steps', (
    tester,
  ) async {
    await _pump(
      tester,
      const ThinkingPanel(thoughts: 'نفهم الطلب.\nنحسب الأرقام.', seconds: 12),
    );
    expect(find.text('فكّر 12 ثانية'), findsOneWidget);
    expect(find.text('نحسب الأرقام.'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('thinking-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('نحسب الأرقام.'), findsOneWidget);
  });

  test('shared chat links are found in text and in the web address', () {
    expect(
      SharedChatLink.tokenIn(
        'شوف https://chatflex.aljidartech.com/s/AbCdEfGhIjKlMnOpQrStUv',
      ),
      'AbCdEfGhIjKlMnOpQrStUv',
    );
    expect(SharedChatLink.tokenIn('https://example.com/x'), isNull);
    expect(
      SharedChatLink.tokenInAddress(
        Uri.parse('https://x.test/app/?share=AbCdEfGhIjKlMnOpQrStUv'),
      ),
      'AbCdEfGhIjKlMnOpQrStUv',
    );
  });

  Future<DeepApi> open(WidgetTester tester) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DeepApi();
    await tester.pumpWidget(MaterialApp(home: ChatScreen(api: api)));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets(
    'one tap turns deep thinking on and its steps stay with the reply',
    (tester) async {
      final api = await open(tester);
      await tester.tap(find.byKey(const ValueKey('deep-think-button')));
      await tester.pumpAndSettle();
      expect(find.text('تفكير عميق'), findsWidgets);
      await tester.enterText(
        find.byKey(const ValueKey('composer')),
        'قارن الباقات',
      );
      await tester.tap(find.byTooltip('إرسال'));
      await tester.pumpAndSettle();
      expect(api.deeps, [true]);
      expect(find.text('فكّر 12 ثانية'), findsOneWidget);
      expect(find.byKey(const ValueKey('reply-table')), findsOneWidget);
      expect(find.byKey(const ValueKey('live-chart')), findsOneWidget);
    },
  );

  testWidgets('sending a friend\'s shared link opens the chat to continue', (
    tester,
  ) async {
    final api = await open(tester);
    await tester.enterText(
      find.byKey(const ValueKey('composer')),
      'https://chatflex.aljidartech.com/s/AbCdEfGhIjKlMnOpQrStUv',
    );
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(api.continued, ['AbCdEfGhIjKlMnOpQrStUv']);
    expect(api.deeps, isEmpty);
    expect(find.text('سؤال صاحبي'), findsOneWidget);
  });
}
