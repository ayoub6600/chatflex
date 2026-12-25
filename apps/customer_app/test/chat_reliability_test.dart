import 'dart:async';
import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeChatApi extends ChatFlexApiClient {
  FakeChatApi() : super(baseUrl: 'https://example.test');

  int historyCalls = 0;
  bool failRefresh = false;
  bool failFirstSend = false;
  bool aiFailsFirst = false;
  bool voiceLimit = false;
  Completer<void>? holdReply;
  final sentKeys = <String>[];
  final personas = <String?>[];
  final levels = <String?>[];
  final searches = <bool>[];
  final tools = <bool>[];
  Map<String, dynamic>? nextQuote;
  final confirmed = <int>[];
  final linking = <String>[];

  @override
  Future<List<Map<String, dynamic>>> linkedApps() async => [
    {'app': 'otlop', 'name': 'أطلب', 'status': 'linked', 'account': 'سالم'},
    {'app': 'taxista', 'name': 'تاكسيستا', 'status': 'available'},
    {'app': 'goalmaster', 'name': 'جول ماستر', 'status': 'soon'},
    {'app': 'facecar', 'name': 'فيس كار', 'status': 'soon'},
  ];

  @override
  Future<Map<String, dynamic>> confirmQuote(int quote) async {
    confirmed.add(quote);
    return {'order_id': 'o9', 'status': 'placed', 'summary': 'في الطريق'};
  }

  final photos = <Uint8List?>[];
  final lenses = <String?>[];
  Completer<List<Map<String, dynamic>>>? delayedRefresh;
  final requests = <int, Completer<List<Map<String, dynamic>>>>{};

  @override
  Future<Map<String, dynamic>> currentUser() async => {'name': 'أيوب'};

  @override
  Future<Map<String, dynamic>> wallet() async => {
    'units_remaining': 0,
    'subscriptions': const [],
  };

  @override
  Future<List<Map<String, dynamic>>> conversations({String? query}) async {
    historyCalls++;
    if (historyCalls > 1 && delayedRefresh != null) {
      return delayedRefresh!.future;
    }
    if (failRefresh && historyCalls > 1) throw Exception('offline');
    return [
      {'id': 1, 'title': 'المحادثة الأولى'},
      {'id': 2, 'title': 'المحادثة الثانية'},
    ];
  }

  @override
  Future<int> createConversation(
    String title, {
    required String requestKey,
  }) async => 3;

  final guestHistories = <int>[];

  @override
  Future<String> guestMessage(
    String content, {
    List<Map<String, String>> history = const [],
  }) async {
    guestHistories.add(history.length);
    return 'هلا بيك 🐙';
  }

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
    sentKeys.add(requestKey);
    personas.add(persona);
    levels.add(level);
    searches.add(search);
    this.tools.add(tools);
    photos.add(photo);
    lenses.add(lens);
    if (voice && voiceLimit) {
      final options = RequestOptions(path: '/messages');
      throw DioException(
        requestOptions: options,
        response: Response(
          requestOptions: options,
          statusCode: 402,
          data: {'code': 'voice_limit'},
        ),
      );
    }
    if (aiFailsFirst && sentKeys.length == 1) {
      throw DioException(
        requestOptions: RequestOptions(path: '/messages'),
        response: Response(
          requestOptions: RequestOptions(path: '/messages'),
          statusCode: 503,
          data: {'status': 'failed'},
        ),
        type: DioExceptionType.badResponse,
      );
    }
    if (holdReply != null) await holdReply!.future;
    if (failFirstSend && sentKeys.length == 1) {
      throw DioException(
        requestOptions: RequestOptions(path: '/messages'),
        type: DioExceptionType.connectionError,
      );
    }
    return [
      {'role': 'user', 'content': content},
      {
        'role': 'assistant',
        'content': 'وصل الرد التجريبي',
        'quote': ?nextQuote,
      },
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> conversationMessages(int id) =>
      (requests[id] ??= Completer<List<Map<String, dynamic>>>()).future;
}

void main() {
  Future<void> start(WidgetTester tester, FakeChatApi api) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: ChatScreen(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('keeps the delivered reply if refreshing history fails', (
    tester,
  ) async {
    final api = FakeChatApi()..failRefresh = true;
    await start(tester, api);
    await tester.enterText(find.byKey(const ValueKey('composer')), 'أهلاً');
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pump();
    await tester.pump();
    expect(find.text('وصل الرد التجريبي'), findsOneWidget);
    expect(
      find.text('تم حفظ الرسالة، لكن تعذّر تحديث قائمة المحادثات.'),
      findsNothing,
    );
    expect(find.textContaining('تعذّر تأكيد وصول الرسالة'), findsNothing);
  });

  testWidgets('retries the same message with the original request key', (
    tester,
  ) async {
    final api = FakeChatApi()..failFirstSend = true;
    await start(tester, api);
    await tester.enterText(find.byKey(const ValueKey('composer')), 'أهلاً');
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pump();
    await tester.pump();
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pump();
    await tester.pump();
    expect(api.sentKeys.length, 2);
    expect(api.sentKeys[0], api.sentKeys[1]);
    expect(find.text('وصل الرد التجريبي'), findsOneWidget);
  });

  testWidgets('when the AI fails once, it quietly tries again with a new key', (
    tester,
  ) async {
    final api = FakeChatApi()..aiFailsFirst = true;
    await start(tester, api);
    await tester.enterText(find.byKey(const ValueKey('composer')), 'أهلاً');
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('typing-dots')), findsOneWidget);
    expect(find.textContaining('تعذّر إكمال'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(api.sentKeys.length, 2);
    expect(api.sentKeys[0], isNot(api.sentKeys[1]));
    expect(find.text('وصل الرد التجريبي'), findsOneWidget);
  });

  testWidgets('ignores a late result from a previously selected conversation', (
    tester,
  ) async {
    final api = FakeChatApi();
    await start(tester, api);
    await tester.tap(find.text('المحادثة الأولى'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('المحادثة الثانية'));
    await tester.pump();
    api.requests[2]!.complete([
      {'role': 'user', 'content': 'السؤال الثاني'},
      {'role': 'assistant', 'content': 'الجواب الثاني'},
    ]);
    await tester.pump();
    api.requests[1]!.complete([
      {'role': 'user', 'content': 'السؤال الأول'},
      {'role': 'assistant', 'content': 'الجواب الأول'},
    ]);
    await tester.pump();
    expect(find.text('السؤال الثاني'), findsOneWidget);
    expect(find.text('السؤال الأول'), findsNothing);
  });

  testWidgets(
    'keeps the reply when opening a conversation during list refresh',
    (tester) async {
      final api = FakeChatApi()
        ..delayedRefresh = Completer<List<Map<String, dynamic>>>();
      await start(tester, api);
      await tester.enterText(find.byKey(const ValueKey('composer')), 'أهلاً');
      await tester.tap(find.byTooltip('إرسال'));
      await tester.pump();
      await tester.pump();
      expect(find.text('وصل الرد التجريبي'), findsOneWidget);
      await tester.tap(find.text('المحادثة الأولى'));
      await tester.pump();
      api.requests[1]!.completeError(Exception('offline'));
      await tester.pump();
      expect(find.text('وصل الرد التجريبي'), findsOneWidget);
      api.delayedRefresh!.complete([]);
      await tester.pump();
    },
  );

  testWidgets(
    'stop ends the wait and a long press puts the message back to edit',
    (tester) async {
      final api = FakeChatApi()..holdReply = Completer<void>();
      await start(tester, api);
      await tester.enterText(
        find.byKey(const ValueKey('composer')),
        'ارسم دكتور',
      );
      await tester.tap(find.byTooltip('إرسال'));
      await tester.pump();
      await tester.pump();
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('send-or-stop')));
      await tester.pump();
      expect(find.textContaining('وقّفت الطلب'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
      // The answer that still comes back is ignored.
      api.holdReply!.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('وصل الرد التجريبي'), findsNothing);

      await tester.longPress(find.text('ارسم دكتور'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('message-edit')));
      await tester.pumpAndSettle();
      final box = tester.widget<TextField>(
        find.byKey(const ValueKey('composer')),
      );
      expect(box.controller!.text, 'ارسم دكتور');
    },
  );
}
