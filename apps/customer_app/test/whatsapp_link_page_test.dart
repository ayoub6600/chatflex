import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/inbox/whatsapp_link_page.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _LinkApi extends ChatFlexApiClient {
  _LinkApi() : super(baseUrl: 'https://example.test');

  final started = <String>[];

  @override
  Future<({String url, String? appUrl})> startLink(String app) async {
    started.add(app);
    return (
      url: 'https://chatflex.example/whatsapp/connect?state=s',
      appUrl: null,
    );
  }
}

Future<void> _open(
  WidgetTester tester,
  ChatFlexApiClient api, {
  required bool coexist,
  bool pending = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: ChatFlexLocalizations.supportedLocales,
      localizationsDelegates: const [
        ChatFlexLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: WhatsAppLinkPage(api: api, coexist: coexist, pending: pending),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('offers the WhatsApp Business app link when Meta allows it', (
    tester,
  ) async {
    final launched = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        launched.add('${call.arguments}');
        return true;
      },
    );
    final api = _LinkApi();
    await _open(tester, api, coexist: true);

    expect(find.byKey(const ValueKey('wa-coexist')), findsOneWidget);
    expect(find.byKey(const ValueKey('wa-number')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('wa-coexist-link')));
    await tester.pumpAndSettle();
    expect(api.started, ['whatsapp']);
  });

  testWidgets('shows only the new number form without coexistence', (
    tester,
  ) async {
    await _open(tester, _LinkApi(), coexist: false);

    expect(find.byKey(const ValueKey('wa-coexist')), findsNothing);
    expect(find.byKey(const ValueKey('wa-number')), findsOneWidget);
  });

  testWidgets('an old unfinished number still lets the shop link its app', (
    tester,
  ) async {
    await _open(tester, _LinkApi(), coexist: true, pending: true);

    expect(find.byKey(const ValueKey('wa-coexist')), findsOneWidget);
    expect(find.byKey(const ValueKey('wa-code')), findsOneWidget);
  });
}
