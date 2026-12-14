import 'dart:math' as math;
import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'study_common.dart';

const _green = Color(0xFF22A06B);
const _red = Color(0xFFE11D48);

void _upgradeIfNeeded(Object error, VoidCallback? onSubscribe) {
  final data = error is DioException ? error.response?.data : null;
  if (data is Map && data['upgrade'] == true) onSubscribe?.call();
}

/// «صحّحلي ورقتي»: a photo of the question and the student's own handwritten
/// answer comes back marked out of 10, step by step, with the right solution.
class PaperScreen extends StatefulWidget {
  const PaperScreen({
    super.key,
    required this.api,
    required this.subject,
    required this.onExplain,
    this.grade,
    this.onSubscribe,
    this.paperId,
    @visibleForTesting this.pickPhotos,
  });

  final ChatFlexApiClient api;
  final String subject;
  final String? grade;
  final int? paperId;
  final VoidCallback? onSubscribe;
  final void Function(StudyChatRequest request) onExplain;
  final Future<List<Uint8List>> Function(bool camera)? pickPhotos;

  @override
  State<PaperScreen> createState() => _PaperScreenState();
}

class _PaperScreenState extends State<PaperScreen> {
  final _question = TextEditingController();
  late String _subject = widget.subject;
  final _photos = <Uint8List>[];
  bool _working = false;
  Map<String, dynamic>? _result;

  @override
  void initState() {
    super.initState();
    if (widget.paperId != null) {
      _working = true;
      widget.api
          .studyPaper(widget.paperId!)
          .then(
            (r) => mounted
                ? setState(() => (_result = r, _working = false))
                : null,
            onError: (Object e) =>
                mounted ? setState(() => _working = false) : null,
          );
    }
  }

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  Future<void> _add(bool camera) async {
    try {
      final picked = widget.pickPhotos != null
          ? await widget.pickPhotos!(camera)
          : await _pick(camera);
      if (mounted) {
        setState(() => _photos.addAll(picked.take(3 - _photos.length)));
      }
    } catch (_) {}
  }

  static Future<List<Uint8List>> _pick(bool camera) async {
    final file = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2000,
      maxHeight: 2000,
      imageQuality: 85,
    );
    return file == null ? const [] : [await file.readAsBytes()];
  }

  Future<void> _mark() async {
    if (_photos.isEmpty) return;
    StudyPrefs.save(subject: _subject);
    setState(() => _working = true);
    try {
      final result = await widget.api.studyMarkPaper(
        subject: _subject,
        grade: widget.grade,
        photos: _photos,
        question: _question.text,
      );
      if (mounted) setState(() => (_result = result, _working = false));
    } catch (e) {
      if (!mounted) return;
      setState(() => _working = false);
      _upgradeIfNeeded(e, widget.onSubscribe);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(studyError(context, e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'صحّحلي ورقتي', 'Mark my answer')),
      ),
      body: SafeArea(
        child: _working
            ? StudyWorking(
                hints: [
                  tr(context, 'نقرا خطك… ✍️', 'Reading your handwriting… ✍️'),
                  tr(
                    context,
                    'نحل السؤال بروحي ونقارن 🧮',
                    'Solving and comparing 🧮',
                  ),
                  tr(
                    context,
                    'نصحح زي الأستاذ ✅❌',
                    'Marking like a teacher ✅❌',
                  ),
                ],
              )
            : _result != null
            ? _resultView(context, _result!)
            : _form(context),
      ),
    );
  }

  Widget _form(BuildContext context) {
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
        Text(
          tr(
            context,
            'صوّر السؤال وحلّك (لين 3 صور)',
            'Photo of the question and your answer (up to 3)',
          ),
          style: title,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < _photos.length; i++)
              GestureDetector(
                onLongPress: () => setState(() => _photos.removeAt(i)),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    _photos[i],
                    width: 92,
                    height: 120,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            if (_photos.length < 3) ...[
              _PickTile(
                key: const ValueKey('paper-camera'),
                icon: Icons.photo_camera_rounded,
                label: tr(context, 'صوّر', 'Camera'),
                onTap: () => _add(true),
              ),
              _PickTile(
                key: const ValueKey('paper-gallery'),
                icon: Icons.photo_library_rounded,
                label: tr(context, 'من الصور', 'Gallery'),
                onTap: () => _add(false),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _question,
          minLines: 1,
          maxLines: 4,
          maxLength: 2000,
          decoration: InputDecoration(
            hintText: tr(
              context,
              'السؤال (اختياري لو مش واضح في الصورة)',
              'The question (optional)',
            ),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey('paper-go'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            backgroundColor: ChatFlexColors.orange,
          ),
          onPressed: _photos.isEmpty ? null : _mark,
          icon: const Icon(Icons.fact_check_rounded),
          label: Text(tr(context, 'صحّح', 'Mark it')),
        ),
        const SizedBox(height: 8),
        Text(
          tr(
            context,
            'التصحيح يحسب رسالة وحدة. صوّر الورقة كاملة وخطك واضح.',
            'Counts as one message. Keep the page and writing clear.',
          ),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _resultView(BuildContext context, Map<String, dynamic> r) {
    final score = r['score'] as int?;
    final steps = ((r['steps'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final solution = ((r['solution'] as List?) ?? const []).cast<String>();
    final color = score == null
        ? ChatFlexColors.orange
        : score >= 8
        ? _green
        : score >= 5
        ? ChatFlexColors.amber
        : _red;
    final subject = StudySubject.of(r['subject'] as String? ?? _subject);
    return ListView(
      key: const ValueKey('paper-result'),
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 8),
            ),
            alignment: Alignment.center,
            child: Text(
              score == null ? '—' : '$score/10',
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if ((r['verdict'] as String? ?? '').isNotEmpty)
          Text(
            r['verdict'] as String,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        const SizedBox(height: 18),
        for (final step in steps)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(
                step['ok'] == true
                    ? Icons.check_circle_rounded
                    : Icons.cancel_rounded,
                color: step['ok'] == true ? _green : _red,
              ),
              title: Text(step['text'] as String? ?? ''),
            ),
          ),
        if (solution.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            tr(context, '✅ الحل الصحيح', '✅ Correct solution'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: SelectableText(
                solution.join('\n'),
                style: const TextStyle(fontSize: 16, height: 1.7),
              ),
            ),
          ),
        ],
        if ((r['tip'] as String? ?? '').isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            color: ChatFlexColors.amber.withValues(alpha: .18),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text('💡 ${r['tip']}'),
            ),
          ),
        ],
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () => widget.onExplain(
            StudyChatRequest(
              subject: subject.id,
              subjectName: subject.name(context),
              grade: widget.grade,
              prompt: tr(
                context,
                'صححت حلي وطلعتلي ${score ?? '?'}/10.\n${r['read'] ?? ''}\nاشرحلي الغلطات بالتفصيل وكيف ما نعاودهاش.',
                'My answer got ${score ?? '?'}/10.\n${r['read'] ?? ''}\nExplain my mistakes in detail.',
              ),
            ),
          ),
          icon: const Icon(Icons.chat_bubble_outline_rounded),
          label: Text(tr(context, 'اشرحلي غلطاتي', 'Explain my mistakes')),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () => setState(() {
            _result = null;
            _photos.clear();
            _question.clear();
          }),
          icon: const Icon(Icons.add_a_photo_rounded),
          label: Text(tr(context, 'صحّح ورقة ثانية', 'Mark another')),
        ),
      ],
    );
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 92,
        height: 120,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.outlineVariant),
          color: scheme.surfaceContainerLow,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: ChatFlexColors.orange),
            const SizedBox(height: 6),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// «الحفظ الذكي»: the cards due today, one at a time. «عرفتها» sends a card
/// further into the future; «ما عرفتهاش» brings it back tomorrow.
class CardsScreen extends StatefulWidget {
  const CardsScreen({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<CardsScreen> createState() => _CardsScreenState();
}

class _CardsScreenState extends State<CardsScreen> {
  List<Map<String, dynamic>>? _cards;
  int _index = 0;
  int _knew = 0;
  bool _flipped = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    widget.api.studyDueCards().then(
      (cards) => mounted ? setState(() => _cards = cards) : null,
      onError: (Object e) => mounted ? setState(() => _error = e) : null,
    );
  }

  Future<void> _answer(bool knew) async {
    final card = _cards![_index];
    setState(() {
      _index++;
      if (knew) _knew++;
      _flipped = false;
    });
    try {
      await widget.api.studyReviewCard(card['id'] as int, knew: knew);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final cards = _cards;
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'الحفظ الذكي', 'Smart review'))),
      body: SafeArea(
        child: cards == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Text(studyError(context, _error!)),
              )
            : cards.isEmpty || _index >= cards.length
            ? _done(context, cards.length)
            : _card(context, cards[_index], cards.length),
      ),
    );
  }

  Widget _done(BuildContext context, int total) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(total == 0 ? '🎉' : '🏁', style: const TextStyle(fontSize: 56)),
          const SizedBox(height: 12),
          Text(
            total == 0
                ? tr(
                    context,
                    'ما عندكش بطاقات اليوم. لخّص ملزمة وتجيك بطاقاتها هنا.',
                    'No cards due. Summarize notes to get cards.',
                  )
                : tr(
                    context,
                    'كملت! عرفت $_knew من $total. اللي ما عرفتهمش يرجعولك بكرة.',
                    'Done! You knew $_knew of $total. Missed ones return tomorrow.',
                  ),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr(context, 'تمام', 'OK')),
          ),
        ],
      ),
    ),
  );

  Widget _card(BuildContext context, Map<String, dynamic> card, int total) {
    final subject = StudySubject.of(card['subject'] as String?);
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          LinearProgressIndicator(
            value: _index / total,
            minHeight: 6,
            borderRadius: BorderRadius.circular(6),
            color: ChatFlexColors.orange,
          ),
          const SizedBox(height: 8),
          Text('${_index + 1} / $total · ${subject.name(context)}'),
          const SizedBox(height: 16),
          Expanded(
            child: GestureDetector(
              key: const ValueKey('review-card'),
              onTap: () => setState(() => _flipped = !_flipped),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: _flipped ? 1 : 0),
                duration: const Duration(milliseconds: 350),
                builder: (context, v, _) {
                  final back = v > .5;
                  return Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, .001)
                      ..rotateY(v * math.pi),
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..rotateY(back ? math.pi : 0),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          color: back
                              ? subject.color
                              : subject.color.withValues(alpha: .12),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          back
                              ? card['answer'] as String
                              : card['question'] as String,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            height: 1.5,
                            color: back ? Colors.white : null,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _flipped
                ? tr(context, 'عرفتها؟', 'Did you know it?')
                : tr(
                    context,
                    'فكّر، وبعدين اضغط تقلب',
                    'Think, then tap to flip',
                  ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('card-forgot'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    foregroundColor: _red,
                  ),
                  onPressed: _flipped ? () => _answer(false) : null,
                  icon: const Icon(Icons.close_rounded),
                  label: Text(tr(context, 'ما عرفتهاش', "Didn't know")),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('card-knew'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: _green,
                  ),
                  onPressed: _flipped ? () => _answer(true) : null,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(tr(context, 'عرفتها', 'Knew it')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// «خطة المذاكرة»: the exam date and subjects become a day-by-day plan, with
/// a reminder every day at the student's hour.
class PlanScreen extends StatefulWidget {
  const PlanScreen({
    super.key,
    required this.api,
    this.grade,
    this.onSubscribe,
  });

  final ChatFlexApiClient api;
  final String? grade;
  final VoidCallback? onSubscribe;

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  Map<String, dynamic>? _plan;
  bool _loading = true;
  bool _editing = false;
  DateTime? _exam;
  final _subjects = <String>{};
  int _perDay = 2;
  int _hour = 18;

  @override
  void initState() {
    super.initState();
    widget.api.studyPlan().then(
      (plan) => mounted
          ? setState(
              () => (_plan = plan, _loading = false, _editing = plan == null),
            )
          : null,
      onError: (Object e) =>
          mounted ? setState(() => (_loading = false, _editing = true)) : null,
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      firstDate: now.add(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 120)),
      initialDate: _exam ?? now.add(const Duration(days: 30)),
    );
    if (picked != null) setState(() => _exam = picked);
  }

  Future<void> _create() async {
    if (_exam == null || _subjects.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              context,
              'اختار تاريخ الامتحان والمواد.',
              'Pick the exam date and subjects.',
            ),
          ),
        ),
      );
      return;
    }
    setState(() => _loading = true);
    final date =
        '${_exam!.year}-${_exam!.month.toString().padLeft(2, '0')}-${_exam!.day.toString().padLeft(2, '0')}';
    try {
      final plan = await widget.api.studyCreatePlan(
        examDate: date,
        subjects: _subjects.toList(),
        grade: widget.grade,
        perDay: _perDay,
        remindHour: _hour,
      );
      if (mounted)
        setState(() => (_plan = plan, _loading = false, _editing = false));
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _upgradeIfNeeded(e, widget.onSubscribe);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(studyError(context, e))));
    }
  }

  Future<void> _toggle(int index, bool done) async {
    try {
      final plan = await widget.api.studyMarkPlanDay(index, done);
      if (mounted) setState(() => _plan = plan);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(studyError(context, e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'خطة المذاكرة', 'Study plan')),
        actions: [
          if (_plan != null && !_editing)
            IconButton(
              tooltip: tr(context, 'خطة جديدة', 'New plan'),
              onPressed: () => setState(() => _editing = true),
              icon: const Icon(Icons.edit_calendar_rounded),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? StudyWorking(
                hints: [
                  tr(
                    context,
                    'نرتبلك الدروس يوم بيوم 🗓️',
                    'Arranging lessons day by day 🗓️',
                  ),
                  tr(context, 'نخليلك أيام مراجعة 🔁', 'Adding review days 🔁'),
                ],
              )
            : _editing
            ? _form(context)
            : _days(context, _plan!),
      ),
    );
  }

  Widget _form(BuildContext context) {
    final title = Theme.of(context).textTheme.titleMedium;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(tr(context, 'امتى امتحانك؟', 'When is your exam?'), style: title),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('plan-date'),
          onPressed: _pickDate,
          icon: const Icon(Icons.event_rounded),
          label: Text(
            _exam == null
                ? tr(context, 'اختار التاريخ', 'Pick the date')
                : MaterialLocalizations.of(context).formatFullDate(_exam!),
          ),
        ),
        const SizedBox(height: 22),
        Text(tr(context, 'المواد', 'Subjects'), style: title),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in StudySubject.all)
              FilterChip(
                key: ValueKey('plan-subject-${s.id}'),
                avatar: Icon(s.icon, size: 16, color: s.color),
                label: Text(s.name(context)),
                selected: _subjects.contains(s.id),
                onSelected: (on) => setState(
                  () => on ? _subjects.add(s.id) : _subjects.remove(s.id),
                ),
              ),
          ],
        ),
        const SizedBox(height: 22),
        Text(tr(context, 'كم درس في اليوم؟', 'Lessons a day'), style: title),
        const SizedBox(height: 10),
        SegmentedButton<int>(
          segments: [
            for (final n in const [1, 2, 3, 4])
              ButtonSegment(value: n, label: Text('$n')),
          ],
          selected: {_perDay},
          onSelectionChanged: (v) => setState(() => _perDay = v.first),
        ),
        const SizedBox(height: 22),
        Text(tr(context, 'ساعة التذكير', 'Reminder time'), style: title),
        const SizedBox(height: 10),
        DropdownButton<int>(
          value: _hour,
          items: [
            for (var h = 6; h <= 23; h++)
              DropdownMenuItem(
                value: h,
                child: Text('${h.toString().padLeft(2, '0')}:00'),
              ),
          ],
          onChanged: (h) => setState(() => _hour = h ?? _hour),
        ),
        const SizedBox(height: 26),
        FilledButton.icon(
          key: const ValueKey('plan-go'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            backgroundColor: ChatFlexColors.orange,
          ),
          onPressed: _create,
          icon: const Icon(Icons.auto_awesome_rounded),
          label: Text(tr(context, 'جهّزلي الخطة', 'Make my plan')),
        ),
      ],
    );
  }

  Widget _days(BuildContext context, Map<String, dynamic> plan) {
    final days = ((plan['days'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final today = (plan['today'] as Map?)?['date'];
    final done = days.where((d) => d['done'] == true).length;
    return ListView.builder(
      key: const ValueKey('plan-days'),
      padding: const EdgeInsets.all(16),
      itemCount: days.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Card(
            color: ChatFlexColors.orange.withValues(alpha: .12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      context,
                      'امتحانك يوم ${plan['exam_date']}',
                      'Exam on ${plan['exam_date']}',
                    ),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: days.isEmpty ? 0 : done / days.length,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(8),
                    color: _green,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr(
                      context,
                      'كمّلت $done من ${days.length} يوم · التذكير الساعة ${plan['remind_hour']}:00',
                      '$done of ${days.length} days done · reminder at ${plan['remind_hour']}:00',
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        final index = i - 1;
        final day = days[index];
        final isToday = day['date'] == today;
        final tasks = ((day['tasks'] as List?) ?? const [])
            .cast<Map<String, dynamic>>();
        return Card(
          key: ValueKey('plan-day-$index'),
          shape: isToday
              ? RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(
                    color: ChatFlexColors.orange,
                    width: 2,
                  ),
                )
              : null,
          child: CheckboxListTile(
            value: day['done'] == true,
            onChanged: (v) => _toggle(index, v ?? false),
            title: Text(
              isToday
                  ? '${day['date']} · ${tr(context, 'اليوم', 'Today')}'
                  : day['date'] as String,
              style: TextStyle(
                fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final t in tasks)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${t['kind'] == 'exam'
                          ? '📝'
                          : t['kind'] == 'review'
                          ? '🔁'
                          : '📖'} '
                      '${StudySubject.of(t['subject'] as String?).name(context)}: ${t['text']}',
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
