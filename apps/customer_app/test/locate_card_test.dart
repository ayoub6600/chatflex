import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/links/current_location.dart';
import 'package:chatflex_customer/src/features/links/locate_card.dart';
import 'package:chatflex_customer/src/features/octopus/octopus_store.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Api extends ChatFlexApiClient {
  _Api() : super(baseUrl: 'https://example.test');

  int checks = 0;

  @override
  Future<String> locationLink() async => 'https://example.test/here/abc';

  @override
  Future<bool> locationReady() async => ++checks >= 3;

  @override
  Future<Map<String, dynamic>> locateQuote(int quote) async => {
    'id': 9,
    'app': 'taxista',
    'app_name': 'تاكسيستا',
    'summary': 'تاكسي للمطار',
    'lines': const [],
    'total_minor': 35000,
  };
}

void main() {
  tearDown(() => calledLook = OctopusLook.classic);

  test('waits for the location, then closes the page', () async {
    final api = _Api();
    Uri? opened;
    var closed = 0;
    final got = await shareCurrentLocation(
      api,
      active: () => true,
      open: (url) async {
        opened = url;
        return true;
      },
      close: () async => closed++,
      every: const Duration(milliseconds: 1),
    );
    expect(got, isTrue);
    expect(opened!.path, '/here/abc');
    expect(api.checks, 3);
    expect(closed, 1);

    final gaveUp = await shareCurrentLocation(
      _Api(),
      active: () => true,
      open: (_) async => true,
      every: const Duration(milliseconds: 1),
      limit: const Duration(milliseconds: 2),
    );
    expect(gaveUp, isFalse);
  });

  testWidgets('one tap on «استعمل موقعي الحالي» turns into the price card', (
    tester,
  ) async {
    var arrives = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LocateCard(
              api: _Api(),
              quote: const {'id': 4, 'app': 'taxista', 'needs_location': true},
              share: (_, {required active}) async => arrives,
            ),
          ),
        ),
      ),
    );
    expect(find.text('منين نركبوك؟'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('locate-use')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('locate-problem')), findsOneWidget);

    arrives = true;
    await tester.tap(find.byKey(const ValueKey('locate-use')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('locate-card')), findsNothing);
    expect(find.byKey(const ValueKey('offer-confirm')), findsOneWidget);
    expect(find.text('35 د.ل'), findsOneWidget);
  });

  test('the app calls the character by the name the customer gave it', () {
    final store = OctopusStore();
    expect('عيون الأخطبوط'.called, 'عيون الأخطبوط');
    store.value = const OctopusLook(name: 'مرجان', character: 'cat');
    expect('عيون الأخطبوط'.called, 'عيون مرجان');
    expect('قول للأخطبوط'.called, 'قول لمرجان');
    expect("Pick the octopus's voice".called, "Pick مرجان's voice");
    store.value = const OctopusLook(character: 'cat');
    expect('عيون الأخطبوط'.called, 'عيون شخصيتك');
    store.dispose();
  });
}
