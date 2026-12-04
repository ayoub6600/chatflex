import 'dart:typed_data';

import 'package:chatflex_customer/src/features/usage/lypay_page.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('choose a plan, attach the receipt and send it for review', (
    tester,
  ) async {
    Map<String, dynamic>? open;
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: LypayPage(
          transfer: LypayTransfer(
            load: () async => {
              'available': true,
              'account': {
                'bank_name': 'مصرف الجمهورية',
                'account_name': 'شات فليكس',
                'account_number': '123-456',
                'iban': null,
                'note': null,
              },
              'open_request': open,
              'last_request': open,
            },
            plans: () async => [
              {
                'code': 'weekly',
                'name_ar': 'أسبوعية',
                'name_en': 'Weekly',
                'price_minor': 5500,
              },
            ],
            send:
                ({
                  required String planCode,
                  required Uint8List receipt,
                  required String filename,
                }) async {
                  sent.add('$planCode:$filename');
                  open = {'reference': 'LP12345678', 'status': 'sent'};
                  return open!;
                },
            pickImage: () async =>
                (bytes: Uint8List.fromList([1, 2, 3]), name: 'r.png'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('123-456'), findsOneWidget);
    final send = find.byKey(const ValueKey('transfer-send'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('transfer-plan-weekly')));
    await tester.pump();
    expect(find.text('5.5 د.ل'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('transfer-pick')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sent, ['weekly:r.png']);
    expect(find.byKey(const ValueKey('transfer-pending')), findsOneWidget);
  });
}
