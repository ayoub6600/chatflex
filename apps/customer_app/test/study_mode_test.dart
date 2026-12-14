import 'dart:convert';
import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/study/note_screen.dart';
import 'package:chatflex_customer/src/features/study/study_common.dart';
import 'package:chatflex_customer/src/features/study/study_page.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StudyApi extends ChatFlexApiClient {
  _StudyApi() : super(baseUrl: 'https://example.test');

  Map<String, dynamic>? quizAsk;
  List<int?>? submitted;
  Map<String, dynamic>? noteAsk;

  static const _questions = [
    {
      'q': 'كم يساوي 3 × 4؟',
      'choices': ['7', '12', '34', '1'],
    },
    {
      'q': 'الماء يغلي عند 100 درجة.',
      'choices': ['صح', 'غلط'],
    },
  ];

  @override
  Future<Map<String, dynamic>> studyOverview() async => {
    'stats': {
      'streak': 3,
      'quizzes': 2,
      'percent': 80,
      'subjects': [
        {'subject': 'math', 'quizzes': 2, 'percent': 80},
      ],
    },
    'notes': [
      {'id': 4, 'subject': 'physics', 'title': 'الحركة'},
    ],
    'quizzes': <Map<String, dynamic>>[],
  };

  @override
  Future<Map<String, dynamic>> studyCreateQuiz({
    required String subject,
    String? grade,
    String? topic,
    int? noteId,
    bool mistakes = false,
    String difficulty = 'medium',
    int count = 10,
  }) async {
    quizAsk = {
      'subject': subject,
      'grade': grade,
      'topic': topic,
      'difficulty': difficulty,
      'count': count,
    };
    return {
      'id': 9,
      'subject': subject,
      'topic': topic,
      'total': 2,
      'finished': false,
      'questions': _questions,
    };
  }

  @override
  Future<Map<String, dynamic>> studySubmitQuiz(
    int id,
    List<int?> answers, {
    int? seconds,
  }) async {
    submitted = answers;
    return {
      'id': id,
      'subject': 'math',
      'topic': 'الضرب',
      'total': 2,
      'score': 1,
      'seconds': 30,
      'finished': true,
      'questions': [
        {
          ..._questions[0],
          'answer': 1,
          'explain': 'ثلاثة في أربعة.',
          'chosen': 1,
        },
        {..._questions[1], 'answer': 0, 'explain': 'صح.', 'chosen': 1},
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> studyCreateNote({
    required String subject,
    String? grade,
    List<Uint8List> photos = const [],
    String? text,
    Uint8List? document,
    String? documentName,
  }) async {
    noteAsk = {'subject': subject, 'photos': photos.length};
    return {
      'id': 5,
      'subject': subject,
      'title': 'الحركة',
      'summary': 'الحركة هي تغير موضع الجسم.',
      'points': ['السرعة = المسافة ÷ الزمن'],
      'terms': [
        {'term': 'التسارع', 'meaning': 'تغير السرعة'},
      ],
      'cards': [
        {'q': 'شن وحدة السرعة؟', 'a': 'م/ث'},
      ],
      'tip': 'احفظ القوانين.',
    };
  }
}

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  localizationsDelegates: const [
    ChatFlexLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: home,
);

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'study.grade': 'sec3',
      'study.subject': 'math',
    });
  });

  testWidgets(
    'a student takes an exam, sees the mark and asks the tutor about a wrong answer',
    (tester) async {
      _tall(tester);
      final api = _StudyApi();
      StudyChatRequest? back;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  back = await Navigator.of(context).push<StudyChatRequest>(
                    MaterialPageRoute(builder: (_) => StudyPage(api: api)),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('🔥 3'), findsOneWidget);
      expect(find.text('الشهادة الثانوية'), findsOneWidget);
      expect(find.text('الحركة'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('study-quiz')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('quiz-topic')), 'الضرب');
      await tester.tap(find.byKey(const ValueKey('difficulty-exam')));
      await tester.tap(find.byKey(const ValueKey('quiz-start')));
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(api.quizAsk, {
        'subject': 'math',
        'grade': 'sec3',
        'topic': 'الضرب',
        'difficulty': 'exam',
        'count': 10,
      });
      expect(find.text('كم يساوي 3 × 4؟'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('choice-0-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('choice-1-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quiz-next')));
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(api.submitted, [1, 1]);
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('💡 ثلاثة في أربعة.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('explain-2')));
      await tester.pumpAndSettle();
      expect(back?.subject, 'math');
      expect(back?.grade, 'sec3');
      expect(back?.prompt, contains('أنا اخترت: غلط'));
      expect(find.text('open'), findsOneWidget);
    },
  );

  testWidgets('photos of notes become a summary with flash cards', (
    tester,
  ) async {
    _tall(tester);
    final api = _StudyApi();
    await tester.pumpWidget(
      _app(
        NoteCreateScreen(
          api: api,
          subject: 'physics',
          onExplain: (_) {},
          pickPhotos: (_) async => [_png, _png],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('note-gallery')));
    await tester.pump();
    expect(find.byType(Image), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('note-go')));
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();

    expect(api.noteAsk, {'subject': 'physics', 'photos': 2});
    expect(find.text('السرعة = المسافة ÷ الزمن'), findsOneWidget);
    expect(find.text('شن وحدة السرعة؟'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('card-0')));
    await tester.pumpAndSettle();
    expect(find.text('م/ث'), findsOneWidget);
  });
}
