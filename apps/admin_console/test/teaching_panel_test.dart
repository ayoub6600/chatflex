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

  final pronunciationRows = <Pronunciation>[];
  final deleted = <int>[];
  final dictationRows = <DictationWord>[
    const DictationWord(
      id: 1,
      heard: 'قرقارش',
      written: 'ڨرڨارش',
      active: false,
      source: 'customer',
      times: 3,
    ),
  ];

  @override
  Future<List<DictationWord>> dictationWords() async => List.of(dictationRows);

  @override
  Future<DictationWord> saveDictationWord({
    int? id,
    required String? heard,
    required String written,
    required bool active,
  }) async {
    final old = dictationRows.where((row) => row.id == id).firstOrNull;
    final entry = DictationWord(
      id: id ?? dictationRows.length + 1,
      heard: heard,
      written: written,
      active: active,
      source: old?.source ?? 'owner',
      times: old?.times ?? 1,
    );
    final at = dictationRows.indexWhere((row) => row.id == entry.id);
    if (at >= 0) {
      dictationRows[at] = entry;
    } else {
      dictationRows.add(entry);
    }
    return entry;
  }

  @override
  Future<List<Pronunciation>> pronunciations() async =>
      List.of(pronunciationRows);

  @override
  Future<Pronunciation> savePronunciation({
    int? id,
    required String phrase,
    required String spoken,
    required bool active,
  }) async {
    final entry = Pronunciation(
      id: id ?? pronunciationRows.length + 1,
      phrase: phrase,
      spoken: spoken,
      active: active,
    );
    pronunciationRows
      ..removeWhere((row) => row.id == entry.id)
      ..add(entry);
    return entry;
  }

  @override
  Future<void> deletePronunciation(int id) async {
    deleted.add(id);
    pronunciationRows.removeWhere((row) => row.id == id);
  }

  @override
  Future<String> previewPronunciation(String text) async {
    var spoken = text;
    for (final row in pronunciationRows) {
      spoken = spoken.replaceAll(row.phrase, row.spoken);
    }
    return spoken;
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

  final rated = <RatedReply>[
    const RatedReply(
      id: 5,
      rating: 'down',
      question: 'شن الجو عندكم؟',
      reply: 'الطقس اليوم مشمس',
      comment: 'قصدي كيف حالك',
      status: 'pending',
    ),
  ];
  final reviews = <Map<String, Object?>>[];

  @override
  Future<RatedReplyPage> ratedReplies({String status = 'pending'}) async {
    final items = rated.where((row) => row.status == status).toList();
    int count(String s) => rated.where((row) => row.status == s).length;
    return RatedReplyPage(
      items: items,
      pending: count('pending'),
      approved: count('approved'),
      rejected: count('rejected'),
    );
  }

  @override
  Future<void> reviewRatedReply(
    int id, {
    required String decision,
    String? idealReply,
  }) async {
    reviews.add({'id': id, 'decision': decision, 'ideal': idealReply});
    final row = rated.firstWhere((r) => r.id == id);
    rated[rated.indexOf(row)] = RatedReply(
      id: id,
      rating: row.rating,
      question: row.question,
      reply: row.reply,
      comment: row.comment,
      idealReply: idealReply,
      status: decision == 'approve' ? 'approved' : 'rejected',
    );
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
  testWidgets('a 👎 needs the right reply before Libo learns it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _TeachingApi();
    await tester.pumpWidget(_app(api, 'ar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تقييمات الزباين'));
    await tester.pumpAndSettle();
    expect(find.text('الطقس اليوم مشمس'), findsOneWidget);
    expect(find.text('ملاحظة الزبون: قصدي كيف حالك'), findsOneWidget);

    await tester.tap(find.text('اعتمده لليبو'));
    await tester.pumpAndSettle();
    expect(api.reviews, isEmpty);
    expect(
      find.text('اكتب الرد الصح قبل ما تعتمد رد عليه 👎.'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey('ideal-5')),
      'الجو تمام الحمد لله',
    );
    await tester.tap(find.text('اعتمده لليبو'));
    await tester.pumpAndSettle();
    expect(api.reviews, [
      {'id': 5, 'decision': 'approve', 'ideal': 'الجو تمام الحمد لله'},
    ]);
    expect(find.text('الطقس اليوم مشمس'), findsNothing);
    expect(find.text('معتمدة (1)'), findsOneWidget);
  });

  testWidgets('owner chat examples can be paused', (tester) async {
    final api = _TeachingApi();
    await tester.pumpWidget(_app(api, 'ar'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('من كلامك'));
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

  testWidgets('owner teaches, tries and deletes a pronunciation', (
    tester,
  ) async {
    final api = _TeachingApi();
    await tester.pumpWidget(_app(api, 'ar'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('النطق'));
    await tester.tap(find.text('النطق'));
    await tester.pumpAndSettle();
    expect(find.text('ما فيش كلمات لتوا.'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'زيد كلمة'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('pronunciation-phrase')),
      'شن',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pronunciation-spoken')),
      'شِنْ',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();
    expect(api.pronunciationRows.single.spoken, 'شِنْ');
    expect(find.text('شِنْ'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('pronunciation-try')),
      'شن الجو',
    );
    await tester.tap(find.text('وريني كيف تنقال'));
    await tester.pumpAndSettle();
    expect(find.text('الصوت حيقرأها هكي: شِنْ الجو'), findsOneWidget);

    await tester.ensureVisible(find.text('شن'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('شن'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('احذف'));
    await tester.pumpAndSettle();
    expect(api.deleted, [1]);
    expect(find.text('ما فيش كلمات لتوا.'), findsOneWidget);
  });

  testWidgets('owner switches on a customer fix and teaches a new word', (
    tester,
  ) async {
    final api = _TeachingApi();
    await tester.pumpWidget(_app(api, 'ar'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('قاموس الإملاء'));
    await tester.tap(find.text('قاموس الإملاء'));
    await tester.pumpAndSettle();
    expect(find.text('1 كلمة تستنى فيك'), findsOneWidget);
    expect(find.textContaining('صلّحها زبون ×3'), findsOneWidget);

    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    expect(api.dictationRows.single.active, isTrue);

    await tester.tap(find.byKey(const ValueKey('dictation-word-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('dictation-word-written')),
      'ChatFlex',
    );
    await tester.tap(find.byKey(const ValueKey('dictation-word-save')));
    await tester.pumpAndSettle();
    expect(api.dictationRows.last.heard, isNull);
    expect(api.dictationRows.last.written, 'ChatFlex');
    expect(find.text('ChatFlex'), findsOneWidget);
  });
}
