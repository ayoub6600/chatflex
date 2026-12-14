import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'note_screen.dart';
import 'quiz_screen.dart';
import 'study_common.dart';

/// «وضع الدراسة»: a private tutor in Libyan Arabic. Explain a problem in the
/// chat, take practice exams, summarize photos of notes, review mistakes.
/// Pops a [StudyChatRequest] when the student wants the tutor in the chat.
class StudyPage extends StatefulWidget {
  const StudyPage({super.key, required this.api, this.onSubscribe});

  final ChatFlexApiClient api;

  /// Opens the subscription card when the day's messages ran out.
  final VoidCallback? onSubscribe;

  @override
  State<StudyPage> createState() => _StudyPageState();
}

class _StudyPageState extends State<StudyPage> {
  Map<String, dynamic>? _data;
  Object? _error;
  String? _grade;
  String _subject = 'math';

  @override
  void initState() {
    super.initState();
    StudyPrefs.load().then((saved) {
      if (!mounted) return;
      setState(() {
        _grade = saved.$1;
        _subject = saved.$2 ?? _subject;
      });
      if (saved.$1 == null) _pickGrade();
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.studyOverview();
      if (mounted) setState(() => (_data = data, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _pickGrade() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr(context, 'في أي سنة تقرا؟', 'Which year are you in?'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            for (final g in studyGrades)
              ListTile(
                key: ValueKey('grade-${g.$1}'),
                leading: Icon(
                  g.$1 == _grade
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: ChatFlexColors.orange,
                ),
                title: Text(tr(context, g.$2, g.$3)),
                onTap: () => Navigator.pop(context, g.$1),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _grade = picked);
    await StudyPrefs.save(grade: picked);
  }

  Future<String?> _pickSubject(String title) {
    var chosen = _subject;
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 14),
                SubjectChips(
                  selected: chosen,
                  onPick: (s) => setSheet(() => chosen = s),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  key: const ValueKey('subject-go'),
                  onPressed: () => Navigator.pop(context, chosen),
                  child: Text(tr(context, 'يلا نبدو', "Let's go")),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _explain() async {
    final subject = await _pickSubject(
      tr(context, 'شن المادة؟', 'Which subject?'),
    );
    if (subject == null || !mounted) return;
    _remember(subject);
    Navigator.pop(
      context,
      StudyChatRequest(
        subject: subject,
        subjectName: StudySubject.of(subject).name(context),
        grade: _grade,
      ),
    );
  }

  void _remember(String subject) {
    setState(() => _subject = subject);
    StudyPrefs.save(subject: subject);
  }

  Future<void> _quiz({bool mistakes = false}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => QuizFlow(
          api: widget.api,
          grade: _grade,
          subject: _subject,
          mistakes: mistakes,
          onSubscribe: widget.onSubscribe,
          onExplain: _backToChat,
        ),
      ),
    );
    _load();
  }

  /// From any screen above this one: close them and open the tutor in the chat.
  void _backToChat(StudyChatRequest request) {
    final me = ModalRoute.of(context);
    Navigator.of(context).popUntil((route) => route == me);
    Navigator.of(context).pop(request);
  }

  Future<void> _summarize() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NoteCreateScreen(
          api: widget.api,
          grade: _grade,
          subject: _subject,
          onSubscribe: widget.onSubscribe,
          onExplain: _backToChat,
        ),
      ),
    );
    _load();
  }

  Future<void> _openNote(int id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NoteScreen(
          api: widget.api,
          noteId: id,
          grade: _grade,
          onSubscribe: widget.onSubscribe,
          onExplain: _backToChat,
        ),
      ),
    );
    _load();
  }

  Future<void> _openQuiz(Map<String, dynamic> quiz) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => QuizFlow(
          api: widget.api,
          grade: _grade,
          subject: quiz['subject'] as String? ?? _subject,
          existingId: quiz['id'] as int,
          onSubscribe: widget.onSubscribe,
          onExplain: _backToChat,
        ),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final stats = (_data?['stats'] as Map?)?.cast<String, dynamic>();
    final notes = ((_data?['notes'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final quizzes = ((_data?['quizzes'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final subjects = ((stats?['subjects'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'وضع الدراسة', 'Study mode'))),
      body: RefreshIndicator(
        color: ChatFlexColors.orange,
        onRefresh: _load,
        child: ListView(
          key: const ValueKey('study-home'),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            _hero(context),
            const SizedBox(height: 14),
            _stats(context, stats),
            const SizedBox(height: 18),
            _actions(context, (stats?['quizzes'] as int? ?? 0) > 0),
            if (_error != null && _data == null) ...[
              const SizedBox(height: 18),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.wifi_off_rounded),
                  title: Text(studyError(context, _error!)),
                  trailing: TextButton(
                    onPressed: _load,
                    child: Text(tr(context, 'عاود', 'Retry')),
                  ),
                ),
              ),
            ],
            if (subjects.isNotEmpty) ...[
              _heading(context, tr(context, 'مستواك في المواد', 'Your level')),
              for (final s in subjects) _subjectLevel(context, s),
            ],
            if (notes.isNotEmpty) ...[
              _heading(context, tr(context, 'ملخصاتك', 'Your summaries')),
              SizedBox(
                height: 112,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: notes.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, i) => _noteCard(context, notes[i]),
                ),
              ),
            ],
            if (quizzes.isNotEmpty) ...[
              _heading(context, tr(context, 'امتحاناتك', 'Your exams')),
              for (final q in quizzes.take(10)) _quizRow(context, q),
            ],
          ],
        ),
      ),
    );
  }

  Widget _hero(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [ChatFlexColors.orange, ChatFlexColors.amber],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(context, 'معلّمك الخصوصي 🎓', 'Your private tutor 🎓'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tr(
                    context,
                    'يشرحلك خطوة بخطوة بالليبي، يمتحنك، ويلخّصلك الملازم من الصور.',
                    'Step-by-step explanations, practice exams and summaries from photos.',
                  ),
                  style: const TextStyle(color: Colors.white, height: 1.4),
                ),
                const SizedBox(height: 12),
                ActionChip(
                  key: const ValueKey('study-grade'),
                  avatar: const Icon(Icons.school_rounded, size: 18),
                  label: Text(gradeName(context, _grade)),
                  onPressed: _pickGrade,
                ),
              ],
            ),
          ),
          const SizedBox(
            width: 84,
            height: 84,
            child: OctopusCharacter(mood: OctopusMood.idle, size: 84),
          ),
        ],
      ),
    );
  }

  Widget _stats(BuildContext context, Map<String, dynamic>? stats) {
    Widget tile(String emoji, String value, String label) => Expanded(
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              Text(
                '$emoji $value',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
    final percent = stats?['percent'];
    return Row(
      children: [
        tile(
          '🔥',
          '${stats?['streak'] ?? 0}',
          tr(context, 'أيام ورا بعض', 'day streak'),
        ),
        const SizedBox(width: 8),
        tile(
          '📝',
          '${stats?['quizzes'] ?? 0}',
          tr(context, 'امتحانات', 'exams'),
        ),
        const SizedBox(width: 8),
        tile(
          '🎯',
          percent == null ? '—' : '$percent%',
          tr(context, 'معدّلك', 'average'),
        ),
      ],
    );
  }

  Widget _actions(BuildContext context, bool canReview) {
    Widget action(
      Key key,
      IconData icon,
      Color color,
      String title,
      String detail,
      VoidCallback onTap,
    ) => Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: key,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: .15),
                child: Icon(icon, color: color),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                detail,
                maxLines: 3,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
    return GridView.count(
      crossAxisCount: MediaQuery.sizeOf(context).width > 700 ? 4 : 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: .95,
      children: [
        action(
          const ValueKey('study-explain'),
          Icons.photo_camera_rounded,
          const Color(0xFF3B82F6),
          tr(context, 'اشرحلي مسألة', 'Explain a problem'),
          tr(
            context,
            'صوّر السؤال ولا اكتبه، ويحلّه خطوة بخطوة.',
            'Snap or type it, solved step by step.',
          ),
          _explain,
        ),
        action(
          const ValueKey('study-quiz'),
          Icons.quiz_rounded,
          const Color(0xFF8B5CF6),
          tr(context, 'امتحان تجريبي', 'Practice exam'),
          tr(
            context,
            'أسئلة بنمط الامتحان وتصحيح فوري مع الشرح.',
            'Exam-style questions, instant marking.',
          ),
          _quiz,
        ),
        action(
          const ValueKey('study-summary'),
          Icons.auto_stories_rounded,
          const Color(0xFF10B981),
          tr(context, 'لخّصلي الملزمة', 'Summarize my notes'),
          tr(
            context,
            'صوّر الصفحات: ملخص، نقاط، مصطلحات وبطاقات.',
            'Photos of pages: summary, points, cards.',
          ),
          _summarize,
        ),
        action(
          const ValueKey('study-mistakes'),
          Icons.replay_rounded,
          const Color(0xFFE11D48),
          tr(context, 'راجع أخطائي', 'Review my mistakes'),
          canReview
              ? tr(
                  context,
                  'أسئلة جديدة على اللي غلطت فيه.',
                  'New questions on what you missed.',
                )
              : tr(
                  context,
                  'تتفتح بعد أول امتحان.',
                  'Opens after your first exam.',
                ),
          canReview
              ? () => _quiz(mistakes: true)
              : () => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      tr(
                        context,
                        'دير امتحان تجريبي أول، وبعدها نراجعوا أخطائك.',
                        'Take a practice exam first.',
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _subjectLevel(BuildContext context, Map<String, dynamic> s) {
    final subject = StudySubject.of(s['subject'] as String?);
    final percent = (s['percent'] as num? ?? 0).toInt();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(subject.icon, color: subject.color, size: 20),
          const SizedBox(width: 8),
          SizedBox(width: 110, child: Text(subject.name(context))),
          Expanded(
            child: LinearProgressIndicator(
              value: percent / 100,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
              color: percent >= 75
                  ? const Color(0xFF22A06B)
                  : percent >= 50
                  ? ChatFlexColors.amber
                  : const Color(0xFFE11D48),
            ),
          ),
          const SizedBox(width: 8),
          Text('$percent%'),
        ],
      ),
    );
  }

  Widget _noteCard(BuildContext context, Map<String, dynamic> note) {
    final subject = StudySubject.of(note['subject'] as String?);
    return SizedBox(
      width: 170,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('note-${note['id']}'),
          onTap: () => _openNote(note['id'] as int),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(subject.icon, color: subject.color),
                const SizedBox(height: 8),
                Text(
                  note['title'] as String? ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  subject.name(context),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _quizRow(BuildContext context, Map<String, dynamic> quiz) {
    final subject = StudySubject.of(quiz['subject'] as String?);
    final score = quiz['score'] as int?;
    final total = quiz['total'] as int? ?? 0;
    final done = quiz['finished_at'] != null;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        key: ValueKey('quiz-${quiz['id']}'),
        leading: CircleAvatar(
          backgroundColor: subject.color.withValues(alpha: .15),
          child: Icon(subject.icon, color: subject.color, size: 20),
        ),
        title: Text(
          quiz['topic'] as String? ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(subject.name(context)),
        trailing: done
            ? Text(
                '$score/$total',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              )
            : Text(tr(context, 'كمّله', 'Continue')),
        onTap: () => _openQuiz(quiz),
      ),
    );
  }
}
