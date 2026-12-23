import 'package:chatflex_customer/src/features/octopus/floating_octopus.dart';
import 'package:chatflex_customer/src/features/octopus/my_octopus_page.dart';
import 'package:chatflex_customer/src/features/octopus/octopus_store.dart';
import 'package:chatflex_customer/src/features/usage/balance_orb.dart';
import 'package:chatflex_customer/src/features/usage/ledger_sheet.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  localizationsDelegates: const [
    ChatFlexLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: home,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('looks read from the server fall back to the classic octopus', () {
    final look = OctopusLook.fromJson({
      'name': ' بوبو ',
      'skin': 'purple',
      'hat': 'chechia',
      'glasses': 'monocle',
      'bubble': false,
    });
    expect(look.name, 'بوبو');
    expect(look.skin, 'purple');
    expect(look.hat, 'chechia');
    expect(look.glasses, 'none');
    expect(look.style, 'classic');
    expect(look.bubble, isFalse);
    expect(OctopusLook.fromJson(look.toJson()), look);
  });

  test('the octopus feels the reply', () {
    expect(feelingForReply('هههه والله نكتة 😂'), OctopusFeeling.laughing);
    expect(feelingForReply('ألف مبروك على النجاح!'), OctopusFeeling.excited);
    expect(feelingForReply('سلامتك، ربي يشفيك'), OctopusFeeling.caring);
    expect(feelingForReply('تمام', reaction: '😮'), OctopusFeeling.surprised);
    expect(feelingForReply('تمام'), OctopusFeeling.happy);
  });

  test('the balance orb fills by what is left', () {
    expect(BalanceOrb.fill(null, 100), 0);
    expect(BalanceOrb.fill(0, 100), 0);
    expect(BalanceOrb.fill(50, 100), .5);
    expect(BalanceOrb.fill(1, 1000), .04);
    expect(BalanceOrb.fill(10, 0), 1);
  });

  testWidgets('dressing the octopus saves the look and name to the account', (
    tester,
  ) async {
    Map<String, dynamic>? sent;
    final store = OctopusStore(save: (look) async => sent = look);
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(MyOctopusPage(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('شخصيتي'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('octopus-skin-purple')));
    await tester.tap(find.byKey(const ValueKey('octopus-style-kitten')));
    await tester.tap(find.byKey(const ValueKey('octopus-hat-chechia')));
    await tester.enterText(find.byKey(const ValueKey('octopus-name')), 'زعتر');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('octopus-save')));
    await tester.pumpAndSettle();

    expect(sent?['name'], 'زعتر');
    expect(sent?['skin'], 'purple');
    expect(sent?['style'], 'kitten');
    expect(sent?['hat'], 'chechia');
    expect(store.value.name, 'زعتر');
    store.dispose();
  });

  testWidgets('another character: a cartoon woman in a hijab, brown skin', (
    tester,
  ) async {
    Map<String, dynamic>? sent;
    final store = OctopusStore(save: (look) async => sent = look);
    tester.view.physicalSize = const Size(900, 2800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(MyOctopusPage(store: store)));
    await tester.pumpAndSettle();
    // The hijab and skin tones are only offered for people.
    expect(find.byKey(const ValueKey('octopus-hat-hijab')), findsNothing);
    expect(find.byKey(const ValueKey('octopus-tone-brown')), findsNothing);
    expect(find.byKey(const ValueKey('octopus-style-kitten')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('octopus-character-woman')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('octopus-style-kitten')), findsNothing);
    expect(find.text('لون اللبس'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('octopus-tone-brown')));
    await tester.ensureVisible(find.byKey(const ValueKey('octopus-hat-hijab')));
    await tester.tap(find.byKey(const ValueKey('octopus-hat-hijab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('octopus-save')));
    await tester.pumpAndSettle();
    expect(sent?['character'], 'woman');
    expect(sent?['tone'], 'brown');
    expect(sent?['hat'], 'hijab');

    // Switching to the man takes the hijab off.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(MyOctopusPage(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('octopus-character-man')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('octopus-save')));
    await tester.pumpAndSettle();
    expect(sent?['character'], 'man');
    expect(sent?['hat'], 'none');
    store.dispose();
  });

  testWidgets('Libyan characters: the grandmother in her rida wears no hat', (
    tester,
  ) async {
    Map<String, dynamic>? sent;
    final store = OctopusStore(save: (look) async => sent = look);
    store.value = const OctopusLook(character: 'man', hat: 'chechia');
    tester.view.physicalSize = const Size(900, 2800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(MyOctopusPage(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('شخصيات ليبية'), findsOneWidget);
    expect(find.byKey(const ValueKey('octopus-hat-chechia')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('octopus-character-hajja')));
    await tester.pumpAndSettle();
    // The rida covers her: no hats and no other clothes to pick.
    expect(find.byKey(const ValueKey('octopus-hat-chechia')), findsNothing);
    expect(find.byKey(const ValueKey('octopus-outfit-farmla')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('octopus-save')));
    await tester.pumpAndSettle();
    expect(sent?['character'], 'hajja');
    expect(sent?['hat'], 'none');
    store.dispose();
  });

  testWidgets('the floating octopus can be tapped and shows its feeling', (
    tester,
  ) async {
    var tapped = 0;
    Widget bubble(int key) => _app(
      Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: FloatingOctopus(
                look: const OctopusLook(name: 'بوبو', hat: 'crown'),
                mood: OctopusMood.speaking,
                feeling: OctopusFeeling.laughing,
                top: 20,
                reactionKey: key,
                emoji: '😂',
                onTap: () => tapped++,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(bubble(0));
    expect(find.bySemanticsLabel('بوبو'), findsOneWidget);
    await tester.tap(find.byType(OctopusCharacter));
    expect(tapped, 1);

    await tester.pumpWidget(bubble(1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('😂'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('😂'), findsNothing);
  });

  testWidgets('tapping the orb opens the numbers, the uses and transactions', (
    tester,
  ) async {
    var walletOpened = false;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: LedgerSheet(
            load: () async => {
              'units_remaining': 70,
              'units_granted': 100,
              'used_today': 4,
              'used_30_days': 30,
              'subscriptions': [
                {
                  'name_ar': 'الشهرية',
                  'name_en': 'Monthly',
                  'units_remaining': 70,
                  'units_granted': 100,
                  'voice_minutes_remaining': 12,
                  'images_remaining': 0,
                  'ends_at': '2027-01-10T10:00:00Z',
                },
              ],
              'days': [
                for (var i = 0; i < 7; i++)
                  {'day': '2026-12-${13 + i}', 'used': i * 2},
              ],
              'by_kind': [
                {'kind': 'message', 'units': 25},
                {'kind': 'shop_assistant', 'units': 5},
              ],
              'entries': [
                {
                  'id': 2,
                  'kind': 'consume',
                  'units': -1,
                  'reason': 'message',
                  'at': '2026-12-19T09:00:00Z',
                },
                {
                  'id': 1,
                  'kind': 'grant',
                  'units': 100,
                  'reason': 'plan',
                  'plan_ar': 'الشهرية',
                  'at': '2026-12-11T09:00:00Z',
                },
              ],
            },
            onWallet: () => walletOpened = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('باقيلك 70 من 100 رسالة'), findsOneWidget);
    expect(find.text('مساعد المحل'), findsOneWidget);
    expect(find.text('+100'), findsOneWidget);
    expect(find.text('-1'), findsOneWidget);
    // 42 messages in 7 days = 6 a day: 70 last about 11 days.
    expect(find.text('على هالحال تكفيك تقريبًا 11 يوم'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ledger-wallet')),
      200,
    );
    await tester.tap(find.byKey(const ValueKey('ledger-wallet')));
    expect(walletOpened, isTrue);
  });
}
