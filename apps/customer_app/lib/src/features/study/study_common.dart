import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Arabic first, English when the app is in English.
String tr(BuildContext context, String ar, String en) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

/// What study mode hands back to the chat: tutor rules for this subject and
/// year, and maybe a first question to send.
class StudyChatRequest {
  const StudyChatRequest({
    required this.subject,
    required this.subjectName,
    this.grade,
    this.prompt,
  });

  final String subject;
  final String subjectName;
  final String? grade;
  final String? prompt;
}

class StudySubject {
  const StudySubject(this.id, this.ar, this.en, this.icon, this.color);

  final String id;
  final String ar;
  final String en;
  final IconData icon;
  final Color color;

  String name(BuildContext context) => tr(context, ar, en);

  static const all = [
    StudySubject(
      'math',
      'الرياضيات',
      'Math',
      Icons.calculate_rounded,
      Color(0xFF3B82F6),
    ),
    StudySubject(
      'physics',
      'الفيزياء',
      'Physics',
      Icons.bolt_rounded,
      Color(0xFF8B5CF6),
    ),
    StudySubject(
      'chemistry',
      'الكيمياء',
      'Chemistry',
      Icons.science_rounded,
      Color(0xFF10B981),
    ),
    StudySubject(
      'biology',
      'الأحياء',
      'Biology',
      Icons.eco_rounded,
      Color(0xFF22A06B),
    ),
    StudySubject(
      'arabic',
      'اللغة العربية',
      'Arabic',
      Icons.menu_book_rounded,
      Color(0xFFB45309),
    ),
    StudySubject(
      'english',
      'الإنجليزي',
      'English',
      Icons.translate_rounded,
      Color(0xFF0EA5E9),
    ),
    StudySubject(
      'islamic',
      'التربية الإسلامية',
      'Islamic studies',
      Icons.mosque_rounded,
      Color(0xFF059669),
    ),
    StudySubject(
      'history',
      'التاريخ',
      'History',
      Icons.account_balance_rounded,
      Color(0xFF9A3412),
    ),
    StudySubject(
      'geography',
      'الجغرافيا',
      'Geography',
      Icons.public_rounded,
      Color(0xFF0D9488),
    ),
    StudySubject(
      'computer',
      'الحاسوب',
      'Computer',
      Icons.computer_rounded,
      Color(0xFF475569),
    ),
    StudySubject(
      'economics',
      'الاقتصاد والمحاسبة',
      'Economics',
      Icons.trending_up_rounded,
      Color(0xFFCA8A04),
    ),
    StudySubject(
      'statistics',
      'الإحصاء',
      'Statistics',
      Icons.bar_chart_rounded,
      Color(0xFF6366F1),
    ),
    StudySubject(
      'medicine',
      'الطب',
      'Medicine',
      Icons.medical_services_rounded,
      Color(0xFFE11D48),
    ),
    StudySubject(
      'engineering',
      'الهندسة',
      'Engineering',
      Icons.architecture_rounded,
      Color(0xFF64748B),
    ),
    StudySubject(
      'law',
      'القانون',
      'Law',
      Icons.gavel_rounded,
      Color(0xFF7C2D12),
    ),
    StudySubject(
      'research',
      'البحث العلمي ومشروع التخرج',
      'Research & graduation project',
      Icons.science_outlined,
      Color(0xFF4F46E5),
    ),
    StudySubject(
      'general',
      'مادة ثانية',
      'Other',
      Icons.school_rounded,
      ChatFlexColors.orange,
    ),
  ];

  static StudySubject of(String? id) =>
      all.firstWhere((s) => s.id == id, orElse: () => all.last);
}

const studyGrades = [
  ('primary', 'ابتدائي', 'Primary'),
  ('prep', 'الشهادة الإعدادية', 'Middle school'),
  ('sec1', 'أولى ثانوي', 'Secondary 1'),
  ('sec2', 'ثانية ثانوي', 'Secondary 2'),
  ('sec3', 'الشهادة الثانوية', 'Final secondary'),
  ('uni', 'الجامعة', 'University'),
];

String gradeName(BuildContext context, String? id) {
  for (final g in studyGrades) {
    if (g.$1 == id) return tr(context, g.$2, g.$3);
  }
  return tr(context, 'اختار سنتك', 'Pick your year');
}

const studyDifficulties = [
  ('easy', 'سهل', 'Easy'),
  ('medium', 'متوسط', 'Medium'),
  ('hard', 'صعب', 'Hard'),
  ('exam', 'نمط الشهادة', 'Exam style'),
];

/// The student's year and last subject, kept on the phone.
class StudyPrefs {
  static Future<(String?, String?)> load() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString('study.grade'), prefs.getString('study.subject'));
  }

  static Future<void> save({String? grade, String? subject}) async {
    final prefs = await SharedPreferences.getInstance();
    if (grade != null) await prefs.setString('study.grade', grade);
    if (subject != null) await prefs.setString('study.subject', subject);
  }
}

/// A friendly error, and the subscription card hint when messages ran out.
String studyError(BuildContext context, Object error) =>
    ChatFlexApiClient.errorMessage(error) ??
    tr(
      context,
      'صار مشكل في الاتصال. جرّب مرة ثانية.',
      'Connection problem. Try again.',
    );

/// The subject picker used by the exam and summary sheets.
class SubjectChips extends StatelessWidget {
  const SubjectChips({super.key, required this.selected, required this.onPick});

  final String selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final s in StudySubject.all)
          ChoiceChip(
            key: ValueKey('subject-${s.id}'),
            avatar: Icon(s.icon, size: 16, color: s.color),
            label: Text(s.name(context)),
            selected: selected == s.id,
            onSelected: (_) => onPick(s.id),
          ),
      ],
    );
  }
}

/// A calm full-screen wait with a moving bar and changing hints.
class StudyWorking extends StatefulWidget {
  const StudyWorking({super.key, required this.hints});

  final List<String> hints;

  @override
  State<StudyWorking> createState() => _StudyWorkingState();
}

class _StudyWorkingState extends State<StudyWorking> {
  int _index = 0;
  late final _ticker = Stream.periodic(const Duration(seconds: 3), (i) => i + 1)
      .listen((i) {
        if (mounted) setState(() => _index = i % widget.hints.length);
      });

  @override
  void initState() {
    super.initState();
    _ticker;
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 120,
              height: 120,
              child: OctopusCharacter(mood: OctopusMood.thinking, size: 120),
            ),
            const SizedBox(height: 24),
            const SizedBox(
              width: 200,
              child: LinearProgressIndicator(
                minHeight: 6,
                borderRadius: BorderRadius.all(Radius.circular(6)),
                color: ChatFlexColors.orange,
              ),
            ),
            const SizedBox(height: 18),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 400),
              child: Text(
                widget.hints[_index],
                key: ValueKey(_index),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
