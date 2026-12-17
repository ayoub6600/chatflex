import 'dart:typed_data';

import 'package:chatflex_customer/src/features/chat/chat_cache.dart';
import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_reliability_test.dart' show FakeChatApi;

DioException _offline() => DioException(
  requestOptions: RequestOptions(path: '/'),
  type: DioExceptionType.connectionError,
);

class HistoryApi extends FakeChatApi {
  bool offline = false;
  final calls = <String>[];
  var chats = <Map<String, dynamic>>[
    {'id': 1, 'title': 'المحادثة الأولى', 'pinned': false},
    {'id': 2, 'title': 'المحادثة الثانية', 'pinned': false},
  ];

  @override
  Future<Map<String, dynamic>> currentUser() async {
    if (offline) throw _offline();
    return {'name': 'أيوب'};
  }

  @override
  Future<List<Map<String, dynamic>>> conversations({String? query}) async {
    if (offline) throw _offline();
    return chats;
  }

  @override
  Future<List<Map<String, dynamic>>> conversationMessages(int id) async {
    if (offline) throw _offline();
    return [
      {'id': 10, 'role': 'user', 'content': 'سؤال محفوظ'},
      {'id': 11, 'role': 'assistant', 'content': 'رد محفوظ'},
    ];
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
  }) async {
    sentKeys.add(requestKey);
    if (offline) throw _offline();
    return [
      {'id': 20, 'role': 'user', 'content': content},
      {'id': 21, 'role': 'assistant', 'content': 'وصل بعد ما رجع النت'},
    ];
  }

  @override
  Future<void> updateConversation(
    int id, {
    String? title,
    bool? pinned,
    String? persona,
  }) async {
    calls.add(['update', id, ?title, ?pinned].join(' '));
    chats = [
      for (final chat in chats)
        chat['id'] == id ? {...chat, 'title': ?title, 'pinned': ?pinned} : chat,
    ];
  }

  @override
  Future<void> deleteConversation(int id) async {
    calls.add('delete $id');
    chats = chats.where((chat) => chat['id'] != id).toList();
  }
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    SharedPreferences.setMockInitialValues({'first_tour_seen_v1': true});
  });

  Future<void> start(WidgetTester tester, HistoryApi api) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(api: api, cache: ChatCache()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> menu(WidgetTester tester, int id, String item) async {
    await tester.tap(find.byKey(ValueKey('conversation-menu-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await tester.pumpAndSettle();
  }

  testWidgets('pin, rename and delete a chat from the list', (tester) async {
    final api = HistoryApi();
    await start(tester, api);
    await menu(tester, 2, 'ثبّت فوق');
    expect(api.calls, ['update 2 true']);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('conversation-2')),
        matching: find.byIcon(Icons.push_pin_rounded),
      ),
      findsOneWidget,
    );

    await menu(tester, 1, 'غيّر الاسم');
    await tester.enterText(
      find.byKey(const ValueKey('rename-conversation-field')),
      'رحلة طرابلس',
    );
    await tester.tap(find.byKey(const ValueKey('confirm-rename-conversation')));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'update 1 رحلة طرابلس');
    expect(find.text('رحلة طرابلس'), findsOneWidget);

    await menu(tester, 1, 'امسح');
    await tester.tap(find.byKey(const ValueKey('confirm-delete-conversation')));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'delete 1');
    expect(find.byKey(const ValueKey('conversation-1')), findsNothing);
  });

  testWidgets('saved chats open with no internet', (tester) async {
    final api = HistoryApi();
    await start(tester, api);
    await tester.tap(find.text('المحادثة الأولى'));
    await tester.pumpAndSettle();
    expect(find.text('رد محفوظ'), findsOneWidget);

    // The app opens again with no internet.
    api.offline = true;
    await tester.pumpWidget(const SizedBox());
    await start(tester, api);
    expect(find.byKey(const ValueKey('offline-banner')), findsOneWidget);
    expect(find.text('المحادثة الثانية'), findsOneWidget);
    await tester.tap(find.text('المحادثة الأولى'));
    await tester.pumpAndSettle();
    expect(find.text('رد محفوظ'), findsOneWidget);
  });

  testWidgets('a message sent offline goes out by itself later', (
    tester,
  ) async {
    final api = HistoryApi();
    await start(tester, api);
    api.offline = true;
    await tester.enterText(find.byKey(const ValueKey('composer')), 'سلام');
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(find.textContaining('رسالتك محفوظة'), findsOneWidget);
    expect(find.byKey(const ValueKey('offline-banner')), findsOneWidget);

    api.offline = false;
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('وصل بعد ما رجع النت'), findsOneWidget);
    expect(api.sentKeys.toSet().length, 1);
    expect(find.byKey(const ValueKey('offline-banner')), findsNothing);
  });
}
