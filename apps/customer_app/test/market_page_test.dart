import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/market/market_page.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _MarketApi extends ChatFlexApiClient {
  _MarketApi() : super(baseUrl: 'https://example.test');

  final added = <String>[];

  @override
  Future<Map<String, dynamic>> market() async => {
    'dollar': {
      'cash': '11.05',
      'bank': '9.2',
      'updated_at': '2026-12-14T02:00:00Z',
      'week': [
        {'day': '2026-12-12', 'rate': '10.9'},
        {'day': '2026-12-13', 'rate': '11'},
        {'day': '2026-12-14', 'rate': '11.05'},
      ],
    },
    'gold': {
      'ounce_usd': 2650.5,
      'updated_at': '2026-12-14T02:50:00Z',
      'grams': [
        {'item': 'gold24', 'karat': 24, 'price': '941.75'},
        {'item': 'gold21', 'karat': 21, 'price': '824'},
        {'item': 'gold18', 'karat': 18, 'price': '706.25'},
      ],
    },
    'fuel': [
      {
        'code': 'petrol',
        'name_ar': 'بنزين',
        'name_en': 'Petrol',
        'unit_ar': 'لتر',
        'unit_en': 'liter',
        'price': '0.15',
      },
    ],
  };

  @override
  Future<List<Map<String, dynamic>>> priceAlerts() async => [];

  @override
  Future<Map<String, dynamic>> addPriceAlert(
    String item,
    String threshold,
  ) async {
    added.add('$item:$threshold');
    return {
      'id': 7,
      'item': item,
      'direction': 'above',
      'threshold': threshold,
      'active': true,
      'triggered_at': null,
      'triggered_price': null,
    };
  }
}

void main() {
  testWidgets('shows dollar, gold and fuel and saves a dollar alert', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MarketApi();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: MarketPage(api: api, signedIn: true),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('11.05'), findsOneWidget);
    expect(find.text('صكوك: 9.2'), findsOneWidget);
    expect(find.text('824'), findsOneWidget);
    expect(find.text('0.15'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('market-add-alert')));
    await tester.pumpAndSettle();
    expect(find.text('السعر توا: 11.05'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('market-alert-threshold')),
      '11.5',
    );
    await tester.tap(find.byKey(const ValueKey('market-alert-save')));
    await tester.pumpAndSettle();

    expect(api.added, ['usd:11.5']);
    expect(find.byKey(const ValueKey('market-alert-7')), findsOneWidget);
    expect(find.text('لما يطلع لـ 11.5'), findsOneWidget);
  });
}
