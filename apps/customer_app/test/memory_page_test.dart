import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/chat/starters.dart';
import 'package:chatflex_customer/src/features/memory/memory_page.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryApi extends ChatFlexApiClient {
  _MemoryApi() : super(baseUrl: 'https://example.test');

  bool enabled = false;
  bool training = false;
  bool adult = true;

  @override
  Future<Map<String, dynamic>> trainingConsent() async => {
    'enabled': training,
    'available': adult,
    'pictures': training ? 3 : 0,
  };

  @override
  Future<Map<String, dynamic>> setTrainingConsent(bool on) async {
    training = on;
    return trainingConsent();
  }

  final items = <Map<String, dynamic>>[
    {
      'id': 1,
      'content': 'خوه أحمد عنده امتحان الخميس',
      'follow_up': 'كيف مشى امتحان أحمد؟',
    },
    {
      'id': 2,
      'content': 'عيد ميلاد أمك اليوم 🎂',
      'follow_up': null,
      'remind_at': '2027-03-05 09:00',
      'repeat': 'yearly',
    },
  ];

  Map<String, dynamic> get _state => {
    'enabled': enabled,
    'items': [...items],
    'opener': null,
    'max_items': 80,
  };

  @override
  Future<Map<String, dynamic>> memory() async => _state;

  @override
  Future<Map<String, dynamic>> setMemoryEnabled(bool on) async {
    enabled = on;
    return _state;
  }

  @override
  Future<Map<String, dynamic>> deleteMemory(int id) async {
    items.removeWhere((item) => item['id'] == id);
    return _state;
  }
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
  testWidgets('«ذاكرتي» shows what it knows, turns on, and deletes', (
    tester,
  ) async {
    final api = _MemoryApi();
    Map<String, dynamic>? changed;
    await tester.pumpWidget(
      _app(MemoryPage(api: api, onChanged: (state) => changed = state)),
    );
    await tester.pump();
    expect(find.text('خوه أحمد عنده امتحان الخميس'), findsOneWidget);
    expect(find.text('بيسألك: كيف مشى امتحان أحمد؟'), findsOneWidget);
    // «ذاكرة الحياة»: the reminder it set by itself, with its time.
    expect(find.text('⏰ يفكّرك كل عام: 2027-03-05 09:00'), findsOneWidget);
    expect(find.textContaining('الذاكرة طافية'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('memory-toggle')));
    await tester.pump();
    expect(api.enabled, isTrue);
    expect(changed?['enabled'], isTrue);
    expect(find.textContaining('الذاكرة طافية'), findsNothing);

    await tester.tap(find.byTooltip('امسح').first);
    await tester.pump();
    await tester.tap(find.byTooltip('امسح').first);
    await tester.pump();
    expect(api.items, isEmpty);
    expect(find.textContaining('ما يعرف عليك'), findsOneWidget);
  });

  testWidgets(
    'training on my pictures is off, asks first, and can be stopped',
    (tester) async {
      final api = _MemoryApi();
      await tester.pumpWidget(_app(MemoryPage(api: api)));
      await tester.pump();
      await tester.pump();
      final toggle = find.byKey(const ValueKey('train-consent-toggle'));
      expect(find.text('ساعد ليبو يتعلّم من صوري'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

      // Closing the explanation is not a yes.
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('ما ناخذوش'), findsOneWidget);
      await tester.tap(find.byType(TextButton).last);
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.training, isFalse);

      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('train-consent-agree')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.training, isTrue);
      expect(find.textContaining('3 صورة'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.training, isFalse);
      expect(find.textContaining('مسحنا صورك'), findsOneWidget);
    },
  );

  testWidgets('an account known to be under 18 does not see the setting', (
    tester,
  ) async {
    await tester.pumpWidget(_app(MemoryPage(api: _MemoryApi()..adult = false)));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('train-consent-toggle')), findsNothing);
  });

  testWidgets('the personality sheet lists the four characters', (
    tester,
  ) async {
    ChatPersona? picked;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: PersonaSheet(
            selected: ChatPersona.chat,
            onPersona: (persona) => picked = persona,
          ),
        ),
      ),
    );
    for (final name in ['مزّاح ليبي', 'رسمي', 'شيخ طيب', 'معلّم صبور']) {
      expect(find.text(name), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('persona-sheikh')));
    expect(picked, ChatPersona.sheikh);
    expect(ChatPersona.fromApi('joker'), ChatPersona.joker);
    expect(ChatPersona.fromApi('pirate'), ChatPersona.chat);
  });
}
