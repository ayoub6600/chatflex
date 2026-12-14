import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'note_screen.dart';
import 'quiz_screen.dart';
import 'study_bank.dart';
import 'study_social.dart';
import 'study_tools.dart';
import 'study_tutors.dart';
import 'study_uni.dart';
import 'study_voice.dart';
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

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    _load();
  }

  void _simulator() => _open(
    QuizFlow(
      api: widget.api,
      grade: _grade,
      subject: _subject,
      simulator: true,
      onSubscribe: widget.onSubscribe,
      onExplain: _backToChat,
    ),
  );

  void _paper({int? id}) => _open(
    PaperScreen(
      api: widget.api,
      subject: _subject,
      grade: _grade,
      paperId: id,
      onSubscribe: widget.onSubscribe,
      onExplain: _backToChat,
    ),
  );

  void _cards() => _open(CardsScreen(api: widget.api));

  void _board() => _open(LeaderboardScreen(api: widget.api));

  void _parents() => _open(ParentScreen(api: widget.api));

  void _voiceStudy() => _open(
    VoiceStudyScreen(
      api: widget.api,
      subject: _subject,
      grade: _grade,
      onSubscribe: widget.onSubscribe,
    ),
  );

  /// «عندي كود تحدي»: a friend's code opens the same questions.
  Future<void> _joinChallenge() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, 'كود التحدي', 'Challenge code')),
        content: TextField(
          key: const ValueKey('challenge-input'),
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(hintText: 'ABC234'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr(context, 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            key: const ValueKey('challenge-join'),
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text(tr(context, 'خش', 'Join')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (code == null || code.isEmpty || !mounted) return;
    try {
      final joined = await widget.api.studyJoinChallenge(code);
      if (!mounted) return;
      final challenge = (joined['challenge'] as Map).cast<String, dynamic>();
      await _open(
        QuizFlow(
          api: widget.api,
          grade: _grade,
          subject: challenge['subject'] as String? ?? _subject,
          existingId: joined['quiz_id'] as int,
          onSubscribe: widget.onSubscribe,
          onExplain: _backToChat,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(studyError(context, e))));
      }
    }
  }

  void _bank() => _open(
    BankScreen(
      api: widget.api,
      grade: _grade,
      onSubscribe: widget.onSubscribe,
      onExplain: _backToChat,
    ),
  );

  void _tutors() => _open(
    TutorsScreen(
      api: widget.api,
      grade: _grade,
      subject: _subject == 'general' ? null : _subject,
    ),
  );

  void _lecture() {
    if (_data?['lectures'] == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              context,
              'تلخيص المحاضرات الصوتية مش متاح توا. صوّر ملزمة الدكتور ولخّصها.',
              'Lecture audio is not available yet. Summarize the notes instead.',
            ),
          ),
        ),
      );
      return;
    }
    _open(
      LectureScreen(
        api: widget.api,
        subject: _subject,
        onSubscribe: widget.onSubscribe,
        onExplain: _backToChat,
      ),
    );
  }

  /// «مساعد البحوث»: the tutor in the chat as a research supervisor.
  void _research() => Navigator.pop(
    context,
    StudyChatRequest(
      subject: 'research',
      subjectName: StudySubject.of('research').name(context),
      grade: 'uni',
    ),
  );

  void _plan() => _open(
    PlanScreen(api: widget.api, grade: _grade, onSubscribe: widget.onSubscribe),
  );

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
            _today(context),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('study-have-code'),
                onPressed: _joinChallenge,
                icon: const Icon(Icons.sports_kabaddi_rounded),
                label: Text(
                  tr(context, 'عندي كود تحدي', 'I have a challenge code'),
                ),
              ),
            ),
            _actions(context, (stats?['quizzes'] as int? ?? 0) > 0),
            if (((_data?['predicted'] as List?) ?? const []).isNotEmpty) ...[
              _heading(
                context,
                tr(context, 'توقع درجتك في الشهادة', 'Your predicted mark'),
              ),
              for (final p
                  in (_data!['predicted'] as List).cast<Map<String, dynamic>>())
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: Icon(
                      StudySubject.of(p['subject'] as String?).icon,
                      color: StudySubject.of(p['subject'] as String?).color,
                    ),
                    title: Text(
                      StudySubject.of(p['subject'] as String?).name(context),
                    ),
                    subtitle: Text(
                      tr(
                        context,
                        'من آخر ${p['exams']} محاكاة',
                        'From your last ${p['exams']} simulations',
                      ),
                    ),
                    trailing: Text(
                      '${p['mark']}/100 · ${p['label']}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
            ],
            if (((_data?['papers'] as List?) ?? const []).isNotEmpty) ...[
              _heading(
                context,
                tr(context, 'أوراقك المصححة', 'Marked answers'),
              ),
              for (final p
                  in (_data!['papers'] as List)
                      .cast<Map<String, dynamic>>()
                      .take(5))
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    key: ValueKey('paper-${p['id']}'),
                    leading: const Icon(Icons.fact_check_rounded),
                    title: Text(
                      StudySubject.of(p['subject'] as String?).name(context),
                    ),
                    trailing: Text(
                      '${p['score'] ?? '—'}/10',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onTap: () => _paper(id: p['id'] as int),
                  ),
                ),
            ],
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

  /// Today's plan and the cards waiting, right at the top.
  Widget _today(BuildContext context) {
    final plan = (_data?['plan'] as Map?)?.cast<String, dynamic>();
    final today = (plan?['today'] as Map?)?.cast<String, dynamic>();
    final due = _data?['cards_due'] as int? ?? 0;
    if (plan == null && due == 0) return const SizedBox.shrink();
    final tasks = ((today?['tasks'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Card(
        margin: EdgeInsets.zero,
        color: ChatFlexColors.orange.withValues(alpha: .08),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (plan != null) ...[
                Row(
                  children: [
                    const Icon(
                      Icons.today_rounded,
                      color: ChatFlexColors.orange,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr(
                          context,
                          'مذاكرة اليوم · باقي ${plan['days_left']} يوم للامتحان',
                          "Today's study · ${plan['days_left']} days left",
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (today?['done'] == true) const Text('✅'),
                  ],
                ),
                const SizedBox(height: 6),
                for (final t in tasks)
                  Text(
                    '• ${StudySubject.of(t['subject'] as String?).name(context)}: ${t['text']}',
                  ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    key: const ValueKey('study-open-plan'),
                    onPressed: _plan,
                    child: Text(tr(context, 'الخطة كاملة', 'Full plan')),
                  ),
                ),
              ],
              if (due > 0)
                FilledButton.tonalIcon(
                  key: const ValueKey('study-cards-due'),
                  onPressed: _cards,
                  icon: const Icon(Icons.style_rounded),
                  label: Text(
                    tr(
                      context,
                      'عندك $due بطاقة للمراجعة اليوم',
                      '$due cards to review today',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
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
          const ValueKey('study-simulator'),
          Icons.workspace_premium_rounded,
          const Color(0xFFCA8A04),
          tr(context, 'محاكي الشهادة', 'Certificate exam'),
          tr(
            context,
            '20 سؤال بالوقت الرسمي ودرجتك من 100.',
            '20 timed questions, marked out of 100.',
          ),
          _simulator,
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
          const ValueKey('study-paper'),
          Icons.fact_check_rounded,
          const Color(0xFF0EA5E9),
          tr(context, 'صحّحلي ورقتي', 'Mark my answer'),
          tr(
            context,
            'صوّر حلك بخط يدك ويصححه زي الأستاذ.',
            'Snap your handwritten answer, marked like a teacher.',
          ),
          () => _paper(),
        ),
        action(
          const ValueKey('study-plan'),
          Icons.event_note_rounded,
          const Color(0xFF6366F1),
          tr(context, 'خطة المذاكرة', 'Study plan'),
          tr(
            context,
            'جدول يوم بيوم لين الامتحان وتذكير كل يوم.',
            'Day-by-day plan with daily reminders.',
          ),
          _plan,
        ),
        action(
          const ValueKey('study-cards'),
          Icons.style_rounded,
          const Color(0xFF14B8A6),
          tr(context, 'الحفظ الذكي', 'Smart review'),
          tr(
            context,
            'البطاقات ترجعلك قبل ما تنساها.',
            'Cards return right before you forget.',
          ),
          _cards,
        ),
        action(
          const ValueKey('study-voice'),
          Icons.headphones_rounded,
          const Color(0xFFDB2777),
          tr(context, 'المذاكرة بالصوت', 'Study by voice'),
          tr(
            context,
            'امتحان شفهي واسمع ملخصاتك وانت ماشي.',
            'Oral exams and summaries read aloud.',
          ),
          _voiceStudy,
        ),
        action(
          const ValueKey('study-board'),
          Icons.emoji_events_rounded,
          const Color(0xFFF59E0B),
          tr(context, 'التحديات ولوحة الشرف', 'Challenges & board'),
          tr(
            context,
            'تحدّى صحابك وشوف ترتيبك في مدينتك.',
            'Challenge friends, see your city rank.',
          ),
          _board,
        ),
        action(
          const ValueKey('study-parents'),
          Icons.family_restroom_rounded,
          const Color(0xFF0D9488),
          tr(context, 'ولي الأمر', 'Parents'),
          tr(
            context,
            'الأهل يتابعوا مذاكرتك بإذنك، وتقرير كل جمعة.',
            'Parents follow your study, with your OK.',
          ),
          _parents,
        ),
        action(
          const ValueKey('study-bank'),
          Icons.inventory_2_rounded,
          const Color(0xFF7C3AED),
          tr(context, 'بنك امتحانات الشهادة', 'Past exam bank'),
          tr(
            context,
            'امتحانات السنين اللي فاتت، وحلّها معانا سؤال بسؤال.',
            'Real past papers, solved question by question.',
          ),
          _bank,
        ),
        action(
          const ValueKey('study-tutors'),
          Icons.co_present_rounded,
          const Color(0xFF059669),
          tr(context, 'مدرّسين ليبيين', 'Libyan teachers'),
          tr(
            context,
            'احجز درس خصوصي مع مدرّس موثوق ومقيّم.',
            'Book a lesson with a rated teacher.',
          ),
          _tutors,
        ),
        if (_grade == 'uni') ...[
          action(
            const ValueKey('study-lecture'),
            Icons.record_voice_over_rounded,
            const Color(0xFF2563EB),
            tr(context, 'لخّصلي المحاضرة', 'Summarize a lecture'),
            tr(
              context,
              'سجّل كلام الدكتور وخذ ملخص وبطاقات.',
              'Record the lecture, get a summary and cards.',
            ),
            _lecture,
          ),
          action(
            const ValueKey('study-research'),
            Icons.science_rounded,
            const Color(0xFF4F46E5),
            tr(context, 'مساعد البحوث', 'Research helper'),
            tr(
              context,
              'العنوان والخطة والمنهجية، بدون مراجع مخترعة.',
              'Topic, outline, method, no made-up sources.',
            ),
            _research,
          ),
        ],
        if (_data?['is_owner'] == true) ...[
          action(
            const ValueKey('study-owner-bank'),
            Icons.admin_panel_settings_rounded,
            const Color(0xFF475569),
            tr(context, 'إدارة بنك الامتحانات', 'Manage exam bank'),
            tr(context, 'زيد أوراق وراجعها.', 'Add and check papers.'),
            () => _open(OwnerBankScreen(api: widget.api)),
          ),
          action(
            const ValueKey('study-owner-tutors'),
            Icons.verified_user_rounded,
            const Color(0xFF475569),
            tr(context, 'إدارة المدرّسين', 'Manage teachers'),
            tr(context, 'اقبل المدرّسين والعمولة.', 'Approve, commission.'),
            () => _open(OwnerTutorsScreen(api: widget.api)),
          ),
        ],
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
