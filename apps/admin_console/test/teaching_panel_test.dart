import 'package:chatflex_admin/session/admin_api.dart';
import 'package:chatflex_admin/session/teaching_panel.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _TeachingApi extends AdminApi {
  final questions = <Escalation>[
    const Escalation(
      id: 7,
      question: 'نبي نطرّش الطلبية',
      reason: 'كلمة نطرّش',
    ),
  ];
  final lessonRows = <DialectLesson>[];
  final answers = <Map<String, Object?>>[];
  bool closed = false;

  @override
  Future<EscalationPage> escalations() async =>
      EscalationPage(items: List.of(questions), pending: questions.length);

  @override
  Future<List<DialectLesson>> lessons() async => List.of(lessonRows);

  final sampleRows = <StyleSample>[
    const StyleSample(
      id: 3,
      text: 'شن الجو يا راجل',
      mood: 'neutral',
      active: true,
    ),
  ];
  final toggles = <int, bool>{};

  @override
  Future<List<StyleSample>> styleSamples() async => List.of(sampleRows);

  @override
  Future<void> setSampleActive(int id, {required bool active}) async {
    toggles[id] = active;
    sampleRows[0] = StyleSample(
      id: id,
      text: sampleRows[0].text,
      mood: 'neutral',
      active: active,
    );
  }

  @override
  Future<DialectLesson> answerEscalation(
    int id, {
    required String answer,
    String? phrase,
    String? customerReply,
  }) async {
    if (closed) {
      throw DioException(
        requestOptions: RequestOptions(path: '/answer'),
        response: Response(
          requestOptions: RequestOptions(path: '/answer'),
          statusCode: 409,
        ),
      );
    }
    answers.add({
      'id': id,
      'answer': answer,
      'phrase': phrase,
      'reply': customerReply,
    });
    questions.removeWhere((question) => question.id == id);
    final lesson = DialectLesson(
      id: 1,
      phrase: phrase!,
      guidance: answer,
      active: true,
      source: 'escalation',
    );
    lessonRows.add(lesson);
    return lesson;
  }

  @override
  Future<DialectLesson> saveLesson({
    int? id,
    required String phrase,
    required String guidance,
    required bool active,
  }) async {
    final lesson = DialectLesson(
      id: id ?? lessonRows.length + 1,
      phrase: phrase,
      guidance: guidance,
      active: active,
      source: 'owner',
    );
    lessonRows.add(lesson);
    return lesson;
  }
}

Widget _app(_TeachingApi api, String locale) => MaterialApp(
  locale: Locale(locale),
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  localizationsDelegates: const [
    ChatFlexLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  theme: ChatFlexTheme.light(),
  home: Scaffold(body: TeachingPanel(api: api)),
);

void main() {
  testWidgets('owner chat examples can be paused', (tester) async {
    final api = _TeachingApi();
    await tester.pumpWidget(_app(api, 'ar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('من كلامك'));
    await tester.pumpAndSettle();
    expect(find.text('شن الجو يا راجل'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(api.toggles, {3: false});
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
  });

  for (final locale in ['ar', 'en']) {
    testWidgets('pending questions fit a narrow $locale screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_app(_TeachingApi(), locale));
      await tester.pumpAndSettle();
      expect(find.text('نبي نطرّش الطلبية'), findsOneWidget);
      expect(
        find.text(
          locale == 'ar'
              ? 'سبب السؤال: كلمة نطرّش'
              : 'Why it asked: كلمة نطرّش',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'answering requires text, replies to the customer and becomes a lesson',
    (tester) async {
      final api = _TeachingApi();
      await tester.pumpWidget(_app(api, 'en'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Teach and close'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Teach and close'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Write at least 2 characters.'), findsNWidgets(2));
      expect(api.answers, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('lesson-phrase')),
        'نطرّش',
      );
      await tester.enterText(
        find.byKey(const ValueKey('lesson-answer')),
        'يعني نبعث',
      );
      await tester.enterText(
        find.byKey(const ValueKey('customer-reply')),
        'تقصد تبعث الطلبية؟',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Teach and close'),
        ),
      );
      await tester.pumpAndSettle();

      expect(api.answers.single, {
        'id': 7,
        'answer': 'يعني نبعث',
        'phrase': 'نطرّش',
        'reply': 'تقصد تبعث الطلبية؟',
      });
      expect(
        find.text('Saved. The assistant uses this lesson from now on.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'No questions waiting. The assistant has understood everything so far.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Lessons'));
      await tester.pumpAndSettle();
      expect(find.text('نطرّش'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
    },
  );

  testWidgets('a question closed elsewhere shows a conflict notice', (
    tester,
  ) async {
    final api = _TeachingApi()..closed = true;
    await tester.pumpWidget(_app(api, 'en'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Teach and close'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('lesson-answer')), 'شرح');
    await tester.tap(find.text('Also reply to the customer'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Teach and close'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('This question was already handled in another session.'),
      findsOneWidget,
    );
  });
}
