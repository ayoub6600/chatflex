import 'dart:convert';

import 'package:chatflex_customer/src/features/chat/card_maker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads what the owner already said from the note', () {
    final note = base64Url
        .encode(utf8.encode(jsonEncode({'n': 10, 'lyd': 25})))
        .replaceAll('=', '');
    expect(CardMaker.prefillOf('تمام 👇\n\n[[CARDS:$note]]'), {
      'n': 10,
      'lyd': 25,
    });
    expect(CardMaker.prefillOf('no note'), isNull);
  });

  testWidgets('asks plan, count and form with buttons, then makes the cards', (
    tester,
  ) async {
    Map<String, Object?>? asked;
    Uri? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CardMaker(
              prefill: const {'n': 10},
              loadOptions: () async => {
                'plans': [
                  {
                    'id': 1,
                    'name_ar': 'باقة 25',
                    'price_lyd': 25,
                    'price_usd_cents': 230,
                  },
                  {'id': 2, 'name_ar': 'باقة 40', 'price_lyd': 40},
                ],
              },
              make:
                  ({
                    required planId,
                    required count,
                    required format,
                    to,
                  }) async {
                    asked = {'plan': planId, 'count': count, 'format': format};
                    return {
                      'codes': ['1111-2222-3333-4444'],
                      'plan': {'name_ar': 'باقة 40', 'lyd': '40 د.ل'},
                      'file': {
                        'url': 'https://example.test/f.pdf',
                        'title': 'كروت',
                      },
                    };
                  },
              open: (url) async => opened = url,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('25 د.ل (\$2.30)'), findsOneWidget);
    // Nothing is made until the plan and form are picked.
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('card-make')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const ValueKey('card-plan-2')));
    await tester.tap(find.byKey(const ValueKey('card-format-pdf')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('card-make')));
    await tester.tap(find.byKey(const ValueKey('card-make')));
    await tester.pumpAndSettle();

    expect(asked, {'plan': 2, 'count': 10, 'format': 'pdf'});
    expect(find.text('1111-2222-3333-4444'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('card-open-file')));
    expect(opened, Uri.parse('https://example.test/f.pdf'));
  });

  testWidgets('the gift picture shows the plan and the number', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: GiftCardPicture(
              code: '1111-2222-3333-4444',
              plan: {'name_ar': 'باقة 25', 'days': 30, 'messages': 600},
              to: 'محمد',
            ),
          ),
        ),
      ),
    );
    expect(find.text('1111-2222-3333-4444'), findsOneWidget);
    expect(find.textContaining('محمد'), findsOneWidget);
  });
}
