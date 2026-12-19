import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:chatflex_customer/src/features/usage/invite_page.dart';
import 'package:chatflex_customer/src/features/usage/wallet_sheet.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_reliability_test.dart' show FakeChatApi;

class BalanceApi extends FakeChatApi {
  BalanceApi(this.units);
  int units;

  @override
  Future<Map<String, dynamic>> wallet() async => {
    'units_remaining': units,
    'subscriptions': [
      {'id': 1, 'units_remaining': units},
    ],
  };
}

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
  testWidgets('history lists plans and refused transfers', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: WalletSheet(
            wallet: () async => {'units_remaining': 0, 'subscriptions': []},
            redeem: (_) async => null,
            history: () async => [
              {
                'id': 'transfer-1',
                'kind': 'transfer',
                'source': 'lypay',
                'name_ar': 'أسبوعية',
                'amount_minor': 5500,
                'status': 'rejected',
                'note': 'الإيصال مش واضح',
                'at': '2026-12-04T10:00:00Z',
              },
              {
                'id': 'plan-1',
                'kind': 'plan',
                'source': 'moamalat',
                'name_ar': 'شهرية',
                'amount_minor': 15000,
                'status': 'active',
                'at': '2026-12-03T10:00:00Z',
              },
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('wallet-history')));
    await tester.pumpAndSettle();
    expect(find.text('سجل المدفوعات'), findsOneWidget);
    expect(find.text('مرفوضة'), findsOneWidget);
    expect(find.text('الإيصال مش واضح'), findsOneWidget);
    expect(find.text('فعّالة'), findsOneWidget);
    expect(find.text('15 د.ل'), findsOneWidget);
  });

  testWidgets('invite shows the code and enters a friend code', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final joined = <String>[];
    var canEnter = true;
    await tester.pumpWidget(
      _app(
        InvitePage(
          access: ReferralAccess(
            load: () async => {
              'code': 'CFAB23CD',
              'invited': 2,
              'rewarded': 1,
              'percent': 1,
              'months': 3,
              'earned_minor': 110,
              'pending_minor': 110,
              'earnings': [
                {
                  'friend': 'سالم م.',
                  'payments': 2,
                  'amount_minor': 110,
                  'until': '2027-03-05',
                },
              ],
              'can_enter_code': canEnter,
              'joined_with_code': !canEnter,
            },
            join: (code) async {
              joined.add(code);
              if (code == 'CFWRONG2') return 'referral_unknown';
              canEnter = false;
              return null;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('CFAB23CD'), findsOneWidget);
    expect(find.text('سالم م.'), findsOneWidget);
    expect(find.text('0.110 د.ل'), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('invite-friend-code')),
      'CFWRONG2',
    );
    await tester.tap(find.byKey(const ValueKey('invite-join')));
    await tester.pumpAndSettle();
    expect(find.text('الكود هذا مش موجود. تأكد منه.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('invite-friend-code')),
      'CFGOOD22',
    );
    await tester.tap(find.byKey(const ValueKey('invite-join')));
    await tester.pumpAndSettle();
    expect(joined, ['CFWRONG2', 'CFGOOD22']);
    expect(find.byKey(const ValueKey('invite-friend-code')), findsNothing);
  });

  testWidgets('a low balance shows a recharge reminder that can be closed', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(ChatScreen(api: BalanceApi(4))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('low-balance')), findsOneWidget);
    expect(find.text('باقيلك 4 رسالة بس. اشحن باش ما تتقطعش.'), findsOneWidget);
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openEndDrawer();
    await tester.pumpAndSettle();
    expect(find.text('المحفظة · 4'), findsOneWidget);
    tester.state<ScaffoldState>(find.byType(Scaffold).first).closeEndDrawer();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('إغلاق'));
    await tester.pump();
    expect(find.byKey(const ValueKey('low-balance')), findsNothing);
  });

  testWidgets('a healthy balance shows the orb, numbers one tap away', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(ChatScreen(api: BalanceApi(120))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('low-balance')), findsNothing);
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openEndDrawer();
    await tester.pumpAndSettle();
    expect(find.text('المحفظة · 120'), findsNothing);
    expect(find.byKey(const ValueKey('balance-orb')), findsOneWidget);
    expect(find.text('رصيدك. اضغط تشوف الأرقام.'), findsOneWidget);
  });
}
