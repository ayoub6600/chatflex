import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/inbox/shop_page.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _ShopApi extends ChatFlexApiClient {
  _ShopApi() : super(baseUrl: 'https://example.test');

  Map<String, dynamic> shop = {
    'name': 'محل النور',
    'auto_reply': false,
    'products': <Map<String, dynamic>>[],
    'faqs': <Map<String, dynamic>>[],
  };
  final saved = <Map<String, dynamic>>[];
  final added = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>> shopProfile() async => shop;

  @override
  Future<Map<String, dynamic>> shopSave(Map<String, dynamic> fields) async {
    saved.add(fields);
    return shop = {...shop, ...fields};
  }

  @override
  Future<Map<String, dynamic>> shopAddItem(
    String kind,
    Map<String, dynamic> item,
  ) async {
    added.add({'kind': kind, ...item});
    return shop = {
      ...shop,
      kind: [
        ...(shop[kind] as List),
        {'id': added.length, ...item},
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> shopPreview(String message) async => {
    'text': 'العطر بـ 85 دينار.',
    'handoff': false,
  };
}

Future<void> _open(WidgetTester tester, ChatFlexApiClient api) async {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: ChatFlexLocalizations.supportedLocales,
      localizationsDelegates: const [
        ChatFlexLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ShopPage(api: api),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the merchant fills the shop, adds a product and tries it', (
    tester,
  ) async {
    final api = _ShopApi();
    await _open(tester, api);

    expect(find.text('محل النور'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('shop-field-hours')),
      'من 9 لين 10',
    );
    await tester.tap(find.byKey(const ValueKey('shop-save-info')));
    await tester.pumpAndSettle();
    expect(api.saved.last['hours'], 'من 9 لين 10');

    await tester.tap(find.byKey(const ValueKey('shop-add-products')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('shop-item-title')),
      'عطر عود',
    );
    await tester.enterText(find.byKey(const ValueKey('shop-item-price')), '85');
    await tester.tap(find.byKey(const ValueKey('shop-item-save')));
    await tester.pumpAndSettle();
    expect(api.added.single['price'], 85.0);
    expect(find.text('عطر عود'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('shop-auto-reply')));
    await tester.pumpAndSettle();
    expect(api.saved.last, {'auto_reply': true});

    await tester.enterText(
      find.byKey(const ValueKey('shop-try-input')),
      'بكم العطر؟',
    );
    await tester.tap(find.byKey(const ValueKey('shop-try-send')));
    await tester.pumpAndSettle();
    expect(find.text('العطر بـ 85 دينار.'), findsOneWidget);
  });
}
