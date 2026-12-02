import 'dart:io';
import 'dart:convert';

import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'Arabic and English catalogs cover the same messages and placeholders',
    () {
      Map<String, dynamic> catalog(String code) =>
          jsonDecode(File('lib/l10n/chatflex_$code.arb').readAsStringSync())
              as Map<String, dynamic>;
      final ar = catalog('ar');
      final en = catalog('en');
      final keys = en.keys.where((key) => !key.startsWith('@')).toSet();
      expect(ar.keys.where((key) => !key.startsWith('@')).toSet(), keys);
      for (final key in keys) {
        expect((ar[key] as String).trim(), isNotEmpty, reason: key);
        expect((en[key] as String).trim(), isNotEmpty, reason: key);
        expect(ar['@$key'], en['@$key'], reason: 'Placeholder metadata: $key');
      }
    },
  );

  test(
    'language preferences restore, isolate apps and reject unsupported locales',
    () async {
      SharedPreferences.setMockInitialValues({'customer': 'en', 'admin': 'ar'});
      final customer = LanguageSettings(storageKey: 'customer');
      final admin = LanguageSettings(storageKey: 'admin');
      await customer.load();
      await admin.load();
      expect(customer.locale.languageCode, 'en');
      expect(admin.locale.languageCode, 'ar');
      expect(await customer.select('fr'), isFalse);
      expect(customer.locale.languageCode, 'en');
      expect(await admin.select('en'), isTrue);
      expect((await SharedPreferences.getInstance()).getString('admin'), 'en');
      customer.dispose();
      admin.dispose();
    },
  );
}
