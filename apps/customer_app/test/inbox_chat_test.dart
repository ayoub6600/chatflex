import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/inbox/inbox_pages.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _ShopApi extends ChatFlexApiClient {
  _ShopApi({this.open = true}) : super(baseUrl: 'https://example.test');

  final bool open;
  final sent = <String>[];

  @override
  Future<Map<String, dynamic>> inboxMessages(
    String channel,
    String customer,
  ) async => {
    'data': [
      {'id': 1, 'direction': 'in', 'type': 'text', 'body': 'عندكم توصيل؟'},
    ],
    'open': open,
  };

  @override
  Future<String> inboxSuggest(
    String channel,
    String customer, {
    String? hint,
  }) async => 'هلا بيك، التوصيل متوفر [السعر].';

  @override
  Future<Map<String, dynamic>> inboxSendText(
    String channel,
    String customer,
    String text,
  ) async {
    sent.add(text);
    return {'id': 2};
  }
}

Future<void> _open(WidgetTester tester, ChatFlexApiClient api) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: ChatFlexLocalizations.supportedLocales,
      localizationsDelegates: const [
        ChatFlexLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: InboxChatPage(
        api: api,
        channel: 'whatsapp',
        customer: '218911111111',
        name: 'سالم',
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('a suggested reply only fills the box; the merchant sends it', (
    tester,
  ) async {
    final api = _ShopApi();
    await _open(tester, api);
    expect(find.text('عندكم توصيل؟'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('inbox-suggest')));
    await tester.pump();
    expect(find.text('هلا بيك، التوصيل متوفر [السعر].'), findsOneWidget);
    expect(api.sent, isEmpty);

    await tester.tap(find.byKey(const ValueKey('inbox-send')));
    await tester.pump();
    expect(api.sent, ['هلا بيك، التوصيل متوفر [السعر].']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('after 24 hours only a paid template is offered', (tester) async {
    await _open(tester, _ShopApi(open: false));
    expect(find.byKey(const ValueKey('inbox-text')), findsNothing);
    expect(find.byKey(const ValueKey('inbox-template')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
