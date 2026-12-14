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
  final items = <Map<String, dynamic>>[
    {
      'id': 1,
      'content': 'خوه أحمد عنده امتحان الخميس',
      'follow_up': 'كيف مشى امتحان أحمد؟',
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
    expect(find.textContaining('الذاكرة طافية'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('memory-toggle')));
    await tester.pump();
    expect(api.enabled, isTrue);
    expect(changed?['enabled'], isTrue);
    expect(find.textContaining('الذاكرة طافية'), findsNothing);

    await tester.tap(find.byTooltip('امسح'));
    await tester.pump();
    expect(api.items, isEmpty);
    expect(find.textContaining('ما يعرف عليك'), findsOneWidget);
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
