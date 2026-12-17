import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/study/note_screen.dart';
import 'package:chatflex_customer/src/features/study/study_bank.dart';
import 'package:chatflex_customer/src/features/study/study_tutors.dart';
import 'package:chatflex_customer/src/features/study/study_common.dart';
import 'package:chatflex_customer/src/features/study/study_page.dart';
import 'package:chatflex_customer/src/features/study/study_social.dart';
import 'package:chatflex_customer/src/features/study/study_tools.dart';
import 'package:chatflex_customer/src/features/study/study_voice.dart';
import 'package:chatflex_customer/src/features/voice/voice_session.dart';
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
  final calls = <String>[];
  final bodies = <String, Object?>{};

  @override
  Future<dynamic> study(String method, String path, {Object? body}) async {
    calls.add('$method $path');
    bodies['$method $path'] = body;
    if (path == '/bank/3') {
      return {
        'id': 3,
        'subject': 'math',
        'grade': 'sec3',
        'title': 'الرياضيات – الشهادة الثانوية 2024 الدور الأول',
        'source': 'نسخة الوزارة',
        'questions': ['أوجد قيمة x إذا كان 2x + 3 = 7', 'عرّف السرعة'],
      };
    }
    if (path.startsWith('/tutors?')) {
      return {
        'cities': ['طرابلس'],
        'tutors': [
          {
            'id': 5,
            'name': 'أستاذ محمد',
            'bio': 'مدرّس رياضيات من 10 سنين.',
            'subjects': ['math', 'physics'],
            'grades': ['sec3'],
            'city': 'طرابلس',
            'price_lyd': 40,
            'online': true,
            'in_person': false,
            'lessons': 12,
            'rating': 4.8,
            'ratings': 9,
          },
        ],
      };
    }
    if (path == '/bookings' && method == 'GET') {
      return [
        {
          'id': 8,
          'subject': 'math',
          'minutes': 60,
          'price_lyd': 40,
          'status': 'accepted',
          'rating': null,
          'tutor': {'id': 5, 'name': 'أستاذ محمد', 'phone': '+218911234567'},
        },
      ];
    }
    return {'id': 1};
  }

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
    int? bankPaperId,
    bool mistakes = false,
    String difficulty = 'medium',
    int count = 10,
    bool simulator = false,
  }) async {
    quizAsk = {
      if (simulator) 'mode': 'exam',
      'bank_paper_id': ?bankPaperId,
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

  final reviewed = <int, bool>{};
  Map<String, dynamic>? planAsk;

  @override
  Future<Map<String, dynamic>> studyMarkPaper({
    required String subject,
    String? grade,
    required List<Uint8List> photos,
    String? question,
  }) async => {
    'id': 1,
    'subject': subject,
    'score': 7,
    'verdict': 'الفكرة صح.',
    'steps': [
      {'ok': true, 'text': 'نقل الحد صح'},
      {'ok': false, 'text': 'قسمت على 3 بدل 2'},
    ],
    'solution': ['2x = 4', 'x = 2'],
    'tip': 'راجع القسمة.',
    'read': 'السؤال: ...',
  };

  @override
  Future<List<Map<String, dynamic>>> studyDueCards() async => [
    {
      'id': 1,
      'subject': 'physics',
      'question': 'وحدة القوة؟',
      'answer': 'نيوتن',
      'box': 0,
    },
    {
      'id': 2,
      'subject': 'physics',
      'question': 'وحدة الشغل؟',
      'answer': 'جول',
      'box': 0,
    },
  ];

  @override
  Future<void> studyReviewCard(int id, {required bool knew}) async {
    reviewed[id] = knew;
  }

  @override
  Future<Map<String, dynamic>?> studyPlan() async => null;

  @override
  Future<Map<String, dynamic>> studyCreatePlan({
    required String examDate,
    required List<String> subjects,
    String? grade,
    int perDay = 2,
    int remindHour = 18,
  }) async {
    planAsk = {'subjects': subjects, 'per_day': perDay, 'hour': remindHour};
    return {
      'exam_date': examDate,
      'subjects': subjects,
      'remind_hour': remindHour,
      'today': {'date': '2026-12-14'},
      'days': [
        {
          'date': '2026-12-14',
          'done': false,
          'tasks': [
            {'subject': 'math', 'text': 'النهايات', 'kind': 'lesson'},
          ],
        },
      ],
    };
  }

  String? childCode;

  @override
  Future<List<Map<String, dynamic>>> studyChildren() async => [];

  @override
  Future<List<Map<String, dynamic>>> studyGuardians() async => [];

  @override
  Future<List<Map<String, dynamic>>> studyAddChild(String code) async {
    childCode = code;
    return [
      {
        'id': 1,
        'name': 'محمد',
        'week': {
          'quizzes': 3,
          'percent': 72,
          'streak': 4,
          'minutes': 25,
          'subjects': [
            {'subject': 'math', 'quizzes': 3, 'percent': 72},
          ],
          'plan': null,
        },
      },
    ];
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

  testWidgets('a handwritten answer comes back marked step by step', (
    tester,
  ) async {
    _tall(tester);
    final api = _StudyApi();
    await tester.pumpWidget(
      _app(
        PaperScreen(
          api: api,
          subject: 'math',
          onExplain: (_) {},
          pickPhotos: (_) async => [_png],
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('paper-camera')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('paper-go')));
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('7/10'), findsOneWidget);
    expect(find.text('قسمت على 3 بدل 2'), findsOneWidget);
    expect(find.textContaining('x = 2'), findsOneWidget);
  });

  testWidgets('smart review sends what the student knew and forgot', (
    tester,
  ) async {
    _tall(tester);
    final api = _StudyApi();
    await tester.pumpWidget(_app(CardsScreen(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('وحدة القوة؟'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('card-knew')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('review-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('card-forgot')));
    await tester.pumpAndSettle();
    expect(api.reviewed, {1: true, 2: false});
    expect(find.textContaining('عرفت 1 من 2'), findsOneWidget);
  });

  testWidgets('a study plan is made from the subjects and shows today', (
    tester,
  ) async {
    _tall(tester);
    final api = _StudyApi();
    await tester.pumpWidget(_app(PlanScreen(api: api, grade: 'sec3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plan-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حسنًا').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plan-subject-math')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('plan-go')));
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(api.planAsk, {
      'subjects': ['math'],
      'per_day': 2,
      'hour': 18,
    });
    expect(find.textContaining('النهايات'), findsOneWidget);
  });

  test(
    'spoken answers are understood as letters, orders, true/false or words',
    () {
      const choices = ['نيوتن', 'جول', 'واط', 'باسكال'];
      expect(matchSpokenAnswer('ب', choices), 1);
      expect(matchSpokenAnswer('الجواب باء', choices), 1);
      expect(matchSpokenAnswer('الثالث', choices), 2);
      expect(matchSpokenAnswer('أظن جول', choices), 1);
      expect(matchSpokenAnswer('ما نعرفش', choices), isNull);
      expect(matchSpokenAnswer('غلط', ['صح', 'غلط']), 1);
      expect(matchSpokenAnswer('صحيح', ['صح', 'غلط']), 0);
    },
  );

  testWidgets('an oral exam reads each question and takes the spoken answer', (
    tester,
  ) async {
    _tall(tester);
    final api = _StudyApi();
    final voice = _FakeVoice(['جيم صح؟ لا، ب', 'غلط']);
    await tester.pumpWidget(
      _app(VoiceStudyScreen(api: api, subject: 'math', voice: voice)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('oral-topic')), 'الضرب');
    await tester.tap(find.byKey(const ValueKey('oral-start')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(api.quizAsk?['count'], 5);
    expect(voice.spoken.any((t) => t.contains('كم يساوي 3 × 4؟')), isTrue);
    expect(api.submitted, [1, 1]);
    expect(find.byKey(const ValueKey('oral-score')), findsOneWidget);
    expect(voice.spoken.last, contains('جبت 1 من 2'));
  });

  testWidgets('a parent adds a child with the shared code and sees the week', (
    tester,
  ) async {
    _tall(tester);
    final api = _StudyApi();
    await tester.pumpWidget(_app(ParentScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('child-code')),
      'ABCD2345',
    );
    await tester.tap(find.byKey(const ValueKey('child-add')));
    await tester.pumpAndSettle();
    expect(api.childCode, 'ABCD2345');
    expect(find.text('محمد'), findsOneWidget);
    expect(find.text('72%'), findsOneWidget);
  });
  testWidgets(
    'a real past paper: solve a question with the tutor, or practise in its style',
    (tester) async {
      _tall(tester);
      final api = _StudyApi();
      StudyChatRequest? asked;
      await tester.pumpWidget(
        _app(
          BankPaperScreen(api: api, paperId: 3, onExplain: (r) => asked = r),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('المصدر: نسخة الوزارة'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bank-solve-1')));
      expect(asked?.subject, 'math');
      expect(asked?.prompt, contains('عرّف السرعة'));

      await tester.tap(find.byKey(const ValueKey('bank-practice')));
      await tester.pumpAndSettle();
      expect(api.quizAsk?['bank_paper_id'], 3);
    },
  );

  testWidgets(
    'a student asks a rated teacher for a lesson and sees the number once accepted',
    (tester) async {
      _tall(tester);
      final api = _StudyApi();
      await tester.pumpWidget(
        _app(TutorsScreen(api: api, grade: 'sec3', subject: 'math')),
      );
      await tester.pumpAndSettle();
      expect(find.text('أستاذ محمد'), findsOneWidget);
      expect(find.textContaining('★ 4.8'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tutor-book-5')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('booking-message')),
        'نبي نراجع التكامل',
      );
      await tester.tap(find.byKey(const ValueKey('booking-send')));
      await tester.pumpAndSettle();
      final body = api.bodies['POST /tutors/5/bookings'] as Map;
      expect(body['subject'], 'math');
      expect(body['message'], 'نبي نراجع التكامل');
      expect(body['minutes'], 60);

      await tester.tap(find.byKey(const ValueKey('tutors-my-lessons')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lesson-whatsapp-8')), findsOneWidget);
    },
  );
}

class _FakeVoice implements VoiceDevice {
  _FakeVoice(this.answers);

  final List<String> answers;
  final spoken = <String>[];

  @override
  Future<List<String>> initialize() async => ['ar-LY'];

  @override
  Future<void> listen({
    required String locale,
    required void Function(String, bool) onResult,
    required void Function(double) onLevel,
    required void Function() onDone,
    required void Function() onError,
    Duration? listenFor,
  }) async {
    final answer = answers.isEmpty ? '' : answers.removeAt(0);
    scheduleMicrotask(() => onResult(answer, true));
  }

  @override
  Future<void> speak(
    String text,
    String language,
    void Function() onStarted,
  ) async {
    spoken.add(text);
  }

  @override
  Future<void> speakGreeting(
    String text,
    String language,
    void Function() onStarted,
  ) => speak(text, language, onStarted);

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> cancelListening() async {}

  @override
  Future<void> stopSpeaking() async {}

  @override
  double get mouth => 0;
}
