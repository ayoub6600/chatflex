import 'package:chatflex_customer/src/features/usage/invite_page.dart';
import 'package:chatflex_customer/src/features/usage/pending_invite.dart';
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
  testWidgets('invite shows free messages and shares the link', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shared = <String>[];
    await tester.pumpWidget(
      _app(
        InvitePage(
          access: ReferralAccess(
            load: () async => {
              'code': 'CFAB23CD',
              'share_url': 'https://chatflex.aljidartech.com/i/CFAB23CD',
              'bonus_messages': 40,
              'friend_messages': 10,
              'inviter_messages': 20,
              'activated': 2,
              'messages_earned': 40,
              'invited': 3,
              'rewarded': 0,
              'percent': 1,
              'months': 3,
              'earned_minor': 0,
              'earnings': const [],
              'can_enter_code': false,
              'joined_with_code': false,
            },
            join: (_) async => null,
            share: (text, _) async => shared.add(text),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('invite-bonus-count')), findsOneWidget);
    expect(find.text('40'), findsOneWidget);
    expect(find.textContaining('تاخذ 20 رسالة مجانية'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('invite-share')));
    await tester.pumpAndSettle();
    expect(shared, hasLength(1));
    expect(
      shared.single,
      contains('https://chatflex.aljidartech.com/i/CFAB23CD'),
    );
    expect(shared.single, contains('10 رسالة هدية'));
  });

  test('a code from an invite link is entered once after sign-in', () async {
    SharedPreferences.setMockInitialValues({});
    expect(
      PendingInvite.codeIn(Uri.parse('https://x/app/?ref=bad code')),
      isNull,
    );
    await PendingInvite.capture(Uri.parse('https://x/app/?ref=cfab23cd'));
    final joined = <String>[];
    Future<String?> join(String code) async {
      joined.add(code);
      return null;
    }

    expect(await PendingInvite.redeem(join), isTrue);
    expect(await PendingInvite.redeem(join), isFalse);
    expect(joined, ['CFAB23CD']);
  });
}
