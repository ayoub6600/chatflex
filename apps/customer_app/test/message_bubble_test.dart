import 'dart:convert';
import 'dart:typed_data';

import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:chatflex_customer/src/features/chat/message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_reliability_test.dart' show FakeChatApi;
import 'voice_session_test.dart' show FakeVoiceDevice;

class RatingApi extends FakeChatApi {
  final ratings = <String>[];
  final reports = <String>[];

  @override
  Future<String> reportMessage(
    int conversationId,
    int messageId,
    String reason, {
    String? note,
  }) async {
    reports.add('$conversationId/$messageId/$reason/${note ?? ''}');
    return 'وصلنا بلاغك';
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
    final result = await super.sendMessage(
      id,
      content,
      requestKey: requestKey,
      voice: voice,
    );
    return [
      {...result.first, 'id': 10},
      {...result.last, 'id': 11},
    ];
  }

  @override
  Future<void> rateMessage(
    int conversationId,
    int messageId,
    String rating, {
    String? comment,
  }) async => ratings.add(
    '$conversationId/$messageId/$rating${comment == null ? '' : '/$comment'}',
  );
}

void main() {
  test('a pending file is told apart from a pending picture', () {
    String marker(String json) =>
        'هيا\n\n[[DRAW:${base64Url.encode(utf8.encode(json)).replaceAll('=', '')}]]';
    expect(
      MessageBubble.makesFile(marker('{"file":"pdf","t":"ملخص","p":"x"}')),
      isTrue,
    );
    expect(MessageBubble.makesFile(marker('{"n":1,"p":"a cat"}')), isFalse);
    expect(MessageBubble.makesFile('بدون ملف'), isFalse);
  });

  Future<RatingApi> chat(
    WidgetTester tester,
    TextDirection direction,
    FakeVoiceDevice device,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    final api = RatingApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: ChatScreen(api: api, voiceDevice: device),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('composer')), 'أهلاً');
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    return api;
  }

  for (final direction in TextDirection.values) {
    testWidgets('octopus on the left, customer on the right ($direction)', (
      tester,
    ) async {
      await chat(tester, direction, FakeVoiceDevice());
      final user = tester.getRect(find.text('أهلاً').last);
      final reply = tester.getRect(find.text('وصل الرد التجريبي'));
      final width =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      expect(user.right, greaterThan(width * .75));
      expect(reply.left, lessThan(width * .25));
      expect(reply.left, lessThan(user.left));
    });
  }

  testWidgets('copy, read aloud, rate and ask again', (tester) async {
    final device = FakeVoiceDevice();
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final api = await chat(tester, TextDirection.rtl, device);

    await tester.tap(find.byKey(const ValueKey('reply-copy-0')));
    await tester.pump();
    expect(clipboard, 'وصل الرد التجريبي');

    await tester.tap(find.byKey(const ValueKey('reply-speak-0')));
    await tester.pumpAndSettle();
    expect(device.spoken, ['وصل الرد التجريبي']);

    await tester.tap(find.byKey(const ValueKey('reply-down-0')));
    await tester.pumpAndSettle();
    expect(api.ratings, ['3/11/down']);
    expect(find.text('شن كان المفروض يكون الرد؟'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('bad-reply-note')),
      ' الجو تمام الحمد لله ',
    );
    await tester.tap(find.byKey(const ValueKey('bad-reply-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(api.ratings, ['3/11/down', '3/11/down/الجو تمام الحمد لله']);
    expect(find.text('شكرًا، وصلت ملاحظتك ونصلحوا الرد'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reply-down-0')));
    await tester.pump();
    expect(api.ratings.last, '3/11/none');

    await tester.enterText(find.byKey(const ValueKey('composer')), 'مسودة');
    await tester.tap(find.byKey(const ValueKey('reply-again-0')));
    await tester.pumpAndSettle();
    expect(api.sentKeys.length, 2);
    expect(find.text('وصل الرد التجريبي'), findsNWidgets(2));
    expect(find.text('مسودة'), findsOneWidget);
  });

  testWidgets('a reply is reported with a reason and a confirmation', (
    tester,
  ) async {
    final api = await chat(tester, TextDirection.rtl, FakeVoiceDevice());

    await tester.tap(find.byKey(const ValueKey('reply-report-0')));
    await tester.pumpAndSettle();
    // Nothing is sent before a reason is picked.
    await tester.tap(find.byKey(const ValueKey('report-send')));
    await tester.pumpAndSettle();
    expect(api.reports, isEmpty);
    await tester.tap(find.byKey(const ValueKey('report-reason-sexual')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('report-note')), 'مش لايق');
    await tester.tap(find.byKey(const ValueKey('report-send')));
    await tester.pumpAndSettle();

    expect(api.reports, ['3/11/sexual/مش لايق']);
    expect(find.text('وصلنا بلاغك'), findsOneWidget);
  });
}
