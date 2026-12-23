import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/memory/libo_learning_card.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Api extends ChatFlexApiClient {
  _Api() : super(baseUrl: 'https://example.test');

  bool enabled = false;
  final calls = <bool>[];

  @override
  Future<Map<String, dynamic>> liboLearning() async => {
    'enabled': enabled,
    'pictures': enabled ? 3 : 0,
  };

  @override
  Future<Map<String, dynamic>> setLiboLearning(bool on) async {
    calls.add(on);
    enabled = on;
    return {'enabled': on, 'pictures': 0, 'deleted': on ? 0 : 3};
  }
}

void main() {
  Future<_Api> pump(WidgetTester tester, {bool enabled = false}) async {
    final api = _Api()..enabled = enabled;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: ChatFlexLocalizations.localizationsDelegates,
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        home: Scaffold(body: LiboLearningCard(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('it is off, and only a clear yes turns it on', (tester) async {
    final api = await pump(tester);
    final toggle = find.byKey(const ValueKey('libo-learn-toggle'));
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.textContaining('وجه حقيقي'), findsOneWidget);
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    expect(api.calls, isEmpty);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('libo-learn-agree')));
    await tester.pumpAndSettle();
    expect(api.calls, [true]);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
  });

  testWidgets('turning it off warns that the pictures are deleted', (
    tester,
  ) async {
    final api = await pump(tester, enabled: true);
    expect(find.textContaining('3'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('libo-learn-toggle')));
    await tester.pumpAndSettle();
    expect(find.textContaining('تتمسح'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('libo-learn-off')));
    await tester.pumpAndSettle();
    expect(api.calls, [false]);
  });
}
