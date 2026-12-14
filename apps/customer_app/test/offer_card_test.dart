import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/links/offer_card.dart';
import 'package:chatflex_customer/src/features/links/route_map.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _TaxiApi extends ChatFlexApiClient {
  _TaxiApi() : super(baseUrl: 'https://example.test');

  final requoted = <String>[];
  final saved = <String>[];

  @override
  Future<Map<String, dynamic>> requote(int quote, String rideType) async {
    requoted.add(rideType);
    return {..._taxi, 'id': 2, 'ride_type': rideType, 'total_minor': 30000};
  }

  @override
  Future<Map<String, dynamic>> confirmQuote(int quote) async => {
    'order_id': '77',
    'status': 'searching',
    'summary': 'ندوروا في كابتن',
    'save_place': {
      'text': 'جامع مولاي محمد، طرابلس',
      'lat': 32.9,
      'lng': 13.18,
    },
  };

  @override
  Future<void> savePlace(
    String app, {
    required String name,
    required String text,
    required double lat,
    required double lng,
  }) async {
    saved.add('$app:$name:$text');
  }
}

class _FoodApi extends ChatFlexApiClient {
  _FoodApi() : super(baseUrl: 'https://example.test');

  int cancelled = 0;

  @override
  Future<Map<String, dynamic>> orderStatus(int quote) async => {
    'order_id': 'o9',
    'status': 'on_the_way',
    'status_ar': 'السايق في الطريق',
    'can_cancel': true,
    'active': true,
  };

  @override
  Future<Map<String, dynamic>> cancelOrder(int quote) async {
    cancelled++;
    return {
      'order_id': 'o9',
      'status': 'cancelled',
      'status_ar': '',
      'can_cancel': false,
      'active': false,
    };
  }
}

const _taxi = <String, dynamic>{
  'id': 1,
  'app': 'taxista',
  'app_name': 'تاكسيستا',
  'summary': 'تاكسي للجامع',
  'lines': [],
  'total_minor': 20000,
  'payment': 'كاش للكابتن',
  'route': {
    'from': {'text': 'قرجي', 'lat': 32.85, 'lng': 13.1},
    'to': {'text': 'جامع مولاي محمد، طرابلس', 'lat': 32.9, 'lng': 13.18},
  },
  'open_ride': false,
  'ride_type': 'economy',
  'ride_type_title': 'عادية',
  'options': [
    {'ride_type': 'economy', 'title': 'عادية', 'price_minor': 20000},
    {'ride_type': 'comfort', 'title': 'مريحة', 'price_minor': 30000},
  ],
};

Future<void> _show(
  WidgetTester tester,
  ChatFlexApiClient api,
  Map<String, dynamic> quote,
) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: ChatFlexLocalizations.supportedLocales,
      localizationsDelegates: const [
        ChatFlexLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Scaffold(
        body: SingleChildScrollView(
          child: OfferCard(api: api, quote: quote),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  test('the map zooms in close for a short trip and out for a long one', () {
    const size = Size(380, 150);
    final near = fitZoom([
      (lat: 32.85, lng: 13.1),
      (lat: 32.86, lng: 13.11),
    ], size);
    final far = fitZoom([
      (lat: 32.85, lng: 13.1),
      (lat: 32.11, lng: 20.07),
    ], size);
    expect(near, greaterThan(far));
    expect(far, lessThanOrEqualTo(7));
  });

  testWidgets(
    'a taxi offer shows the route, changes ride type, then offers to save the place',
    (tester) async {
      final api = _TaxiApi();
      await _show(tester, api, Map.of(_taxi));

      expect(find.byKey(const ValueKey('route-map')), findsOneWidget);
      expect(find.text('من: قرجي'), findsOneWidget);
      expect(find.text('لين: جامع مولاي محمد، طرابلس'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ride-comfort')));
      await tester.pump();
      expect(api.requoted, ['comfort']);
      expect(find.text('30 د.ل'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('offer-confirm')));
      await tester.pump();
      expect(find.byKey(const ValueKey('offer-save-ask')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('offer-save')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الخدمة'));
      await tester.pumpAndSettle();
      expect(api.saved, ['taxista:الخدمة:جامع مولاي محمد، طرابلس']);
      expect(find.byKey(const ValueKey('offer-save-result')), findsOneWidget);
    },
  );

  testWidgets('an open ride shows the meter instead of a price', (
    tester,
  ) async {
    await _show(tester, _TaxiApi(), {
      ..._taxi,
      'route': {
        'from': {'text': 'قرجي', 'lat': 32.85, 'lng': 13.1},
      },
      'open_ride': true,
      'total_minor': null,
      'options': [],
      'meter': {'opening_minor': 5000, 'per_km_minor': 1500},
    });

    expect(find.text('رحلة مفتوحة، بالعداد'), findsOneWidget);
    expect(find.text('بالعداد'), findsOneWidget);
    expect(
      find.text('فتح العداد 5 د.ل، وبعدها 1.5 د.ل للكيلو'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a reopened order shows its status, refreshes and can be cancelled',
    (tester) async {
      final api = _FoodApi();
      await _show(tester, api, {
        'id': 5,
        'app': 'otlop',
        'app_name': 'أطلب',
        'summary': 'بيتزا من مطعم الريف',
        'lines': [],
        'total_minor': 30000,
        'payment': 'كاش',
        'state': 'ordered',
        'order': {
          'order_id': 'o9',
          'status': 'preparing',
          'status_ar': 'المطعم يجهز فيه',
          'can_cancel': true,
          'active': true,
        },
      });

      expect(find.byKey(const ValueKey('offer-confirm')), findsNothing);
      expect(find.text('الحالة: المطعم يجهز فيه'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('offer-refresh')));
      await tester.pump();
      expect(find.text('الحالة: السايق في الطريق'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('offer-cancel')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('offer-cancel-yes')));
      await tester.pumpAndSettle();
      expect(api.cancelled, 1);
      expect(find.text('الحالة: تلغى الطلب'), findsOneWidget);
      expect(find.byKey(const ValueKey('offer-cancel')), findsNothing);
    },
  );

  testWidgets('an expired offer cannot be confirmed', (tester) async {
    await _show(tester, _TaxiApi(), {..._taxi, 'state': 'expired'});
    expect(find.byKey(const ValueKey('offer-confirm')), findsNothing);
    expect(find.byKey(const ValueKey('offer-expired')), findsOneWidget);
  });
}
