import 'dart:async';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'study_common.dart';
import 'study_social.dart';

enum _Stage { setup, working, taking, submitting, results, failed }

/// «امتحان تجريبي»: pick a subject and topic, answer one question at a time
/// against the clock, then see the mark with every right answer explained.
class QuizFlow extends StatefulWidget {
  const QuizFlow({
    super.key,
    required this.api,
    required this.subject,
    required this.onExplain,
    this.grade,
    this.mistakes = false,
    this.simulator = false,
    this.noteId,
    this.noteTitle,
    this.bankPaperId,
    this.existingId,
    this.onSubscribe,
  });

  final ChatFlexApiClient api;
  final String subject;
  final String? grade;
  final bool mistakes;

  /// «محاكي امتحان الشهادة»: 20 questions against the official clock, out of 100.
  final bool simulator;
  final int? noteId;
  final String? noteTitle;

  /// «امتحان على نمطه»: new questions in the style of a real past paper.
  final int? bankPaperId;
  final int? existingId;
  final VoidCallback? onSubscribe;
  final void Function(StudyChatRequest request) onExplain;

  @override
  State<QuizFlow> createState() => _QuizFlowState();
}

class _QuizFlowState extends State<QuizFlow> {
  final _topic = TextEditingController();
  final _pages = PageController();
  late String _subject = widget.subject;
  String _difficulty = 'medium';
  int _count = 10;
  _Stage _stage = _Stage.setup;
  String? _error;
  Map<String, dynamic>? _quiz;
  List<int?> _answers = [];
  int _index = 0;
  final _clock = Stopwatch();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (widget.existingId != null) {
      _open(widget.existingId!);
    } else if (widget.mistakes ||
        widget.noteId != null ||
        widget.bankPaperId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _topic.dispose();
    _pages.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _questions =>
      ((_quiz?['questions'] as List?) ?? const []).cast<Map<String, dynamic>>();

  Future<void> _open(int id) async {
    setState(() => _stage = _Stage.working);
    try {
      _show(await widget.api.studyQuiz(id));
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> _start() async {
    if (!widget.simulator &&
        !widget.mistakes &&
        widget.noteId == null &&
        widget.bankPaperId == null &&
        _topic.text.trim().length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              context,
              'اكتب الدرس ولا الموضوع.',
              'Write the lesson or topic.',
            ),
          ),
        ),
      );
      return;
    }
    StudyPrefs.save(subject: _subject);
    setState(() => _stage = _Stage.working);
    try {
      _show(
        await widget.api.studyCreateQuiz(
          subject: _subject,
          grade: widget.grade,
          topic: _topic.text,
          noteId: widget.noteId,
          bankPaperId: widget.bankPaperId,
          mistakes: widget.mistakes,
          difficulty: _difficulty,
          count: _count,
          simulator: widget.simulator,
        ),
      );
    } catch (e) {
      _fail(e);
    }
  }

  void _show(Map<String, dynamic> quiz) {
    if (!mounted) return;
    final finished = quiz['finished'] == true;
    setState(() {
      _quiz = quiz;
      _answers = List<int?>.filled((quiz['total'] as int?) ?? 0, null);
      _index = 0;
      _stage = finished ? _Stage.results : _Stage.taking;
    });
    if (!finished) {
      _clock
        ..reset()
        ..start();
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        // The official clock ran out: the paper is handed in as it is.
        if (_left != null &&
            _left! <= Duration.zero &&
            _stage == _Stage.taking) {
          _submit(force: true);
        }
      });
    }
  }

  void _fail(Object e) {
    if (!mounted) return;
    final data = e is DioException ? e.response?.data : null;
    if (data is Map && data['upgrade'] == true) widget.onSubscribe?.call();
    setState(() {
      _error = studyError(context, e);
      _stage = _quiz == null ? _Stage.failed : _Stage.taking;
    });
  }

  /// Time left on a timed exam, null when there is no clock.
  Duration? get _left {
    final limit = _quiz?['time_limit'] as int?;
    return limit == null ? null : Duration(seconds: limit) - _clock.elapsed;
  }

  Future<void> _submit({bool force = false}) async {
    final empty = _answers.where((a) => a == null).length;
    if (empty > 0 && !force) {
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr(context, 'تسلّم الامتحان؟', 'Hand in?')),
          content: Text(
            tr(
              context,
              'باقيلك $empty أسئلة ما جاوبتش عليهم.',
              '$empty questions are unanswered.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr(context, 'نكمّل', 'Keep going')),
            ),
            FilledButton(
              key: const ValueKey('quiz-confirm-submit'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr(context, 'سلّم', 'Hand in')),
            ),
          ],
        ),
      );
      if (go != true) return;
    }
    _clock.stop();
    _tick?.cancel();
    setState(() => _stage = _Stage.submitting);
    try {
      final marked = await widget.api.studySubmitQuiz(
        _quiz!['id'] as int,
        _answers,
        seconds: _clock.elapsed.inSeconds,
      );
      if (mounted) setState(() => (_quiz = marked, _stage = _Stage.results));
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> _challenge() async {
    try {
      final challenge = await widget.api.studyCreateChallenge(
        _quiz!['id'] as int,
      );
      if (!mounted) return;
      setState(() => _quiz = {..._quiz!, 'challenge_id': 1});
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ChallengeScreen(api: widget.api, challenge: challenge),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(studyError(context, e))));
      }
    }
  }

  void _explain(Map<String, dynamic> q) {
    final choices = (q['choices'] as List).cast<String>();
    final right = choices[q['answer'] as int];
    final chosen = q['chosen'] as int?;
    widget.onExplain(
      StudyChatRequest(
        subject: _quiz?['subject'] as String? ?? _subject,
        subjectName: StudySubject.of(_quiz?['subject'] as String?)
            .name(context),
        grade: widget.grade,
        prompt: tr(
          context,
          'اشرحلي السؤال هذا بالتفصيل:\n${q['q']}\nالاختيارات: ${choices.join(' / ')}\nالجواب الصح: $right'
              '${chosen != null && chosen != q['answer'] ? '\nأنا اخترت: ${choices[chosen]}، ليش غلط؟' : ''}',
          'Explain this question in detail:\n${q['q']}\nChoices: ${choices.join(' / ')}\nRight answer: $right'
              '${chosen != null && chosen != q['answer'] ? '\nI chose: ${choices[chosen]}. Why is it wrong?' : ''}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subject = StudySubject.of(_quiz?['subject'] as String? ?? _subject);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _stage == _Stage.taking
              ? '${subject.name(context)} · ${_format(_left == null ? _clock.elapsed : (_left!.isNegative ? Duration.zero : _left!))}'
              : widget.simulator || _quiz?['mode'] == 'exam'
              ? tr(context, 'محاكي امتحان الشهادة', 'Certificate exam')
              : tr(context, 'امتحان تجريبي', 'Practice exam'),
        ),
      ),
      body: SafeArea(
        child: switch (_stage) {
          _Stage.setup => _setup(context),
          _Stage.working => StudyWorking(
            hints: [
              if (widget.simulator)
                tr(
                  context,
                  'نجهزلك ورقة امتحان كاملة (20 سؤال)… ⏳',
                  'Preparing a full paper (20 questions)… ⏳',
                ),
              tr(context, 'قاعد نجهزلك الأسئلة…', 'Writing your questions…'),
              tr(
                context,
                'نراجع الأجوبة مرتين ✍️',
                'Double-checking answers ✍️',
              ),
              tr(
                context,
                'بنمط الامتحان الليبي 🇱🇾',
                'Libyan exam style 🇱🇾',
              ),
            ],
          ),
          _Stage.submitting => StudyWorking(
            hints: [tr(context, 'نصحّح…', 'Marking…')],
          ),
          _Stage.taking => _taking(context),
          _Stage.results => _results(context),
          _Stage.failed => _failed(context),
        },
      ),
    );
  }

  static String _format(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Widget _failed(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.sentiment_dissatisfied_rounded, size: 48),
          const SizedBox(height: 12),
          Text(_error ?? '', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => setState(() => _stage = _Stage.setup),
            child: Text(tr(context, 'جرّب مرة ثانية', 'Try again')),
          ),
        ],
      ),
    ),
  );

  Widget _setup(BuildContext context) {
    final title = Theme.of(context).textTheme.titleMedium;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(tr(context, 'المادة', 'Subject'), style: title),
        const SizedBox(height: 10),
        SubjectChips(
          selected: _subject,
          onPick: (s) => setState(() => _subject = s),
        ),
        const SizedBox(height: 22),
        Text(tr(context, 'الدرس ولا الموضوع', 'Lesson or topic'), style: title),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('quiz-topic'),
          controller: _topic,
          maxLength: 300,
          minLines: 1,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: tr(
              context,
              widget.simulator ? 'اتركها فاضية للمنهج كامل، ولا اكتب الوحدات' : 'مثلًا: التفاضل، قوانين نيوتن، الجدول الدوري، الفعل المضارع…',
              'e.g. derivatives, Newton’s laws, the periodic table…',
            ),
            border: const OutlineInputBorder(),
          ),
        ),
        if (widget.simulator)
          Card(
            color: ChatFlexColors.orange.withValues(alpha: .1),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                tr(
                  context,
                  '🎓 20 سؤال بنمط امتحان الشهادة الليبية، وعندك 40 دقيقة. لما يخلص الوقت الورقة تتسلم بروحها، وتاخذ درجتك من 100 وتقديرك.',
                  '🎓 20 certificate-style questions in 40 minutes. Marked out of 100.',
                ),
                style: const TextStyle(height: 1.5),
              ),
            ),
          ),
        if (!widget.simulator) ...[
          const SizedBox(height: 12),
          Text(tr(context, 'عدد الأسئلة', 'Questions'), style: title),
          const SizedBox(height: 10),
          SegmentedButton<int>(
            segments: [
              for (final n in const [5, 10, 15])
                ButtonSegment(value: n, label: Text('$n')),
            ],
            selected: {_count},
            onSelectionChanged: (v) => setState(() => _count = v.first),
          ),
          const SizedBox(height: 22),
          Text(tr(context, 'المستوى', 'Level'), style: title),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (final d in studyDifficulties)
                ChoiceChip(
                  key: ValueKey('difficulty-${d.$1}'),
                  label: Text(tr(context, d.$2, d.$3)),
                  selected: _difficulty == d.$1,
                  onSelected: (_) => setState(() => _difficulty = d.$1),
                ),
            ],
          ),
        ],
        const SizedBox(height: 28),
        FilledButton.icon(
          key: const ValueKey('quiz-start'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            backgroundColor: ChatFlexColors.orange,
          ),
          onPressed: _start,
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(tr(context, 'ابدا الامتحان', 'Start the exam')),
        ),
        const SizedBox(height: 8),
        Text(
          tr(
            context,
            'الامتحان يحسب رسالة وحدة من رصيدك.',
            'An exam counts as one message.',
          ),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _taking(BuildContext context) {
    final questions = _questions;
    final scheme = Theme.of(context).colorScheme;
    final last = _index == questions.length - 1;
    return Column(
      children: [
        LinearProgressIndicator(
          value: (_index + 1) / questions.length,
          minHeight: 5,
          color: ChatFlexColors.orange,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Row(
            children: [
              Text(
                tr(
                  context,
                  'سؤال ${_index + 1} من ${questions.length}',
                  'Question ${_index + 1} of ${questions.length}',
                ),
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const Spacer(),
              Text(
                tr(
                  context,
                  'جاوبت ${_answers.whereType<int>().length}',
                  '${_answers.whereType<int>().length} answered',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Expanded(
          child: PageView.builder(
            controller: _pages,
            itemCount: questions.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) {
              final q = questions[i];
              final choices = (q['choices'] as List).cast<String>();
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    q['q'] as String,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 20),
                  for (var c = 0; c < choices.length; c++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ChoiceTile(
                        key: ValueKey('choice-$i-$c'),
                        letter: _letter(context, c),
                        text: choices[c],
                        selected: _answers[i] == c,
                        scheme: scheme,
                        onTap: () {
                          setState(() => _answers[i] = c);
                          if (i < questions.length - 1) {
                            Future.delayed(
                              const Duration(milliseconds: 280),
                              () {
                                if (mounted &&
                                    _pages.hasClients &&
                                    _index == i) {
                                  _pages.nextPage(
                                    duration: const Duration(milliseconds: 260),
                                    curve: Curves.easeOut,
                                  );
                                }
                              },
                            );
                          }
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(_error!, style: TextStyle(color: scheme.error)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              IconButton.outlined(
                onPressed: _index == 0
                    ? null
                    : () => _pages.previousPage(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOut,
                      ),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('quiz-next'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor: last ? ChatFlexColors.orange : null,
                  ),
                  onPressed: last
                      ? _submit
                      : () => _pages.nextPage(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOut,
                        ),
                  child: Text(
                    last
                        ? tr(context, 'سلّم الامتحان', 'Hand in')
                        : tr(context, 'التالي', 'Next'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _letter(BuildContext context, int i) =>
      tr(context, 'أبجده'[i], 'ABCDE'[i]);

  Widget _results(BuildContext context) {
    final score = _quiz?['score'] as int? ?? 0;
    final total = _quiz?['total'] as int? ?? 1;
    final percent = total == 0 ? 0 : (100 * score / total).round();
    final simulated = _quiz?['mode'] == 'exam';
    final label = _quiz?['grade_label'] as String?;
    final seconds = _quiz?['seconds'] as int?;
    final (emoji, message) = percent >= 90
        ? (
            '🏆',
            tr(
              context,
              'ممتاز! انت جاهز للامتحان.',
              'Excellent! You are ready.',
            ),
          )
        : percent >= 75
        ? ('🌟', tr(context, 'عفارم عليك! مستوى قوي.', 'Great work!'))
        : percent >= 50
        ? (
            '💪',
            tr(
              context,
              'باهي، راجع أخطائك وتطلع أحسن.',
              'Good. Review your mistakes.',
            ),
          )
        : (
            '📚',
            tr(
              context,
              'ولا يهمك، راجع الشرح وعاود. نقدروا عليها!',
              'No worries, review and retry.',
            ),
          );
    final color = percent >= 75
        ? const Color(0xFF22A06B)
        : percent >= 50
        ? ChatFlexColors.amber
        : const Color(0xFFE11D48);
    final questions = _questions;
    return ListView(
      key: const ValueKey('quiz-results'),
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: SizedBox(
            width: 150,
            height: 150,
            child: Stack(
              fit: StackFit.expand,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: percent / 100),
                  duration: const Duration(milliseconds: 900),
                  builder: (_, v, _) => CircularProgressIndicator(
                    value: v,
                    strokeWidth: 12,
                    color: color,
                    backgroundColor: color.withValues(alpha: .15),
                  ),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        simulated ? '$percent' : '$score/$total',
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        simulated
                            ? tr(context, 'من 100', 'out of 100')
                            : '$percent%',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (simulated && label != null)
          Center(
            child: Chip(
              key: const ValueKey('grade-label'),
              backgroundColor: color.withValues(alpha: .15),
              label: Text(
                tr(context, 'التقدير: $label', 'Grade: $label'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        Text(
          '$emoji $message',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (seconds != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr(
                context,
                'الوقت: ${_format(Duration(seconds: seconds))}',
                'Time: ${_format(Duration(seconds: seconds))}',
              ),
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('quiz-again'),
                onPressed: () => setState(() {
                  _quiz = null;
                  _error = null;
                  _stage = _Stage.setup;
                }),
                icon: const Icon(Icons.refresh_rounded),
                label: Text(tr(context, 'امتحان جديد', 'New exam')),
              ),
            ),
            if (score < total) ...[
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('quiz-review-mistakes'),
                  onPressed: () => Navigator.of(context).pushReplacement(
                    MaterialPageRoute<void>(
                      builder: (_) => QuizFlow(
                        api: widget.api,
                        subject: _quiz?['subject'] as String? ?? _subject,
                        grade: widget.grade,
                        mistakes: true,
                        onSubscribe: widget.onSubscribe,
                        onExplain: widget.onExplain,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.replay_rounded),
                  label: Text(tr(context, 'راجع أخطائي', 'Review mistakes')),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        FilledButton.tonalIcon(
          key: const ValueKey('quiz-challenge'),
          onPressed: _challenge,
          icon: const Icon(Icons.sports_kabaddi_rounded),
          label: Text(
            _quiz?['challenge_id'] != null
                ? tr(context, 'شوف ترتيب التحدي', 'See the challenge ranking')
                : tr(context, 'تحدّى صاحبك بنفس الأسئلة', 'Challenge a friend'),
          ),
        ),
        const SizedBox(height: 22),
        Text(
          tr(context, 'الأجوبة والشرح', 'Answers explained'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < questions.length; i++)
          _ReviewCard(
            number: i + 1,
            question: questions[i],
            letter: (c) => _letter(context, c),
            onExplain: () => _explain(questions[i]),
          ),
      ],
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    super.key,
    required this.letter,
    required this.text,
    required this.selected,
    required this.scheme,
    required this.onTap,
  });

  final String letter;
  final String text;
  final bool selected;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? ChatFlexColors.orange : scheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
        color: selected
            ? ChatFlexColors.orange.withValues(alpha: .1)
            : scheme.surfaceContainerLow,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: selected
                      ? ChatFlexColors.orange
                      : scheme.surfaceContainerHighest,
                  child: Text(
                    letter,
                    style: TextStyle(
                      color: selected ? Colors.white : scheme.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(text, style: const TextStyle(fontSize: 16)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.number,
    required this.question,
    required this.letter,
    required this.onExplain,
  });

  final int number;
  final Map<String, dynamic> question;
  final String Function(int) letter;
  final VoidCallback onExplain;

  @override
  Widget build(BuildContext context) {
    final choices = (question['choices'] as List).cast<String>();
    final answer = question['answer'] as int;
    final chosen = question['chosen'] as int?;
    final right = chosen == answer;
    const green = Color(0xFF22A06B);
    const red = Color(0xFFE11D48);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  right ? Icons.check_circle_rounded : Icons.cancel_rounded,
                  color: right ? green : red,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$number. ${question['q']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (var c = 0; c < choices.length; c++)
              if (c == answer || c == chosen)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${c == answer ? '✅' : '❌'} ${letter(c)}) ${choices[c]}',
                    style: TextStyle(color: c == answer ? green : red),
                  ),
                ),
            if (chosen == null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(tr(context, '⚪ ما جاوبتش', '⚪ Not answered')),
              ),
            if ((question['explain'] as String? ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '💡 ${question['explain']}',
                style: const TextStyle(height: 1.5),
              ),
            ],
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: ValueKey('explain-$number'),
                onPressed: onExplain,
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                label: Text(tr(context, 'اشرحلي أكثر', 'Explain more')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
