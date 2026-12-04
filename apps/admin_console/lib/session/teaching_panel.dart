import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'admin_api.dart';

enum _TeachingView { questions, lessons, samples, pronunciation }

/// Owner console page for teaching the assistant the Libyan dialect and
/// answering the questions it escalated because it did not understand.
class TeachingPanel extends StatefulWidget {
  const TeachingPanel({super.key, required this.api});
  final AdminApi api;
  @override
  State<TeachingPanel> createState() => _TeachingPanelState();
}

class _TeachingPanelState extends State<TeachingPanel> {
  _TeachingView _view = _TeachingView.questions;
  EscalationPage? _questions;
  List<DialectLesson>? _lessons;
  List<StyleSample>? _samples;
  List<Pronunciation>? _pronunciations;
  final _tryText = TextEditingController();
  String? _trySpoken;
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;
  String? _notice;
  bool _noticeIsError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final results = await Future.wait([
        widget.api.escalations(),
        widget.api.lessons(),
        widget.api.styleSamples(),
        widget.api.pronunciations(),
      ]);
      if (!mounted) return;
      setState(() {
        _questions = results[0] as EscalationPage;
        _lessons = results[1] as List<DialectLesson>;
        _samples = results[2] as List<StyleSample>;
        _pronunciations = results[3] as List<Pronunciation>;
      });
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() action, String? success) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    final l10n = context.l10n;
    try {
      await action();
      _notice = success;
      _noticeIsError = false;
    } catch (error) {
      final conflict =
          error is DioException && error.response?.statusCode == 409;
      _notice = conflict ? l10n.questionClosed : l10n.teachingSaveError;
      _noticeIsError = true;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  Future<void> _answer(Escalation question) async {
    final result = await showDialog<_AnswerDraft>(
      context: context,
      builder: (context) => _AnswerDialog(question: question),
    );
    if (result == null || !mounted) return;
    await _run(
      () => widget.api.answerEscalation(
        question.id,
        answer: result.answer,
        phrase: result.phrase,
        customerReply: result.customerReply,
      ),
      context.l10n.answerSaved,
    );
  }

  Future<void> _editLesson([DialectLesson? lesson]) async {
    final result = await showDialog<_LessonDraft>(
      context: context,
      builder: (context) => _LessonDialog(lesson: lesson),
    );
    if (result == null || !mounted) return;
    await _run(
      () => widget.api.saveLesson(
        id: lesson?.id,
        phrase: result.phrase,
        guidance: result.guidance,
        active: result.active,
      ),
      context.l10n.answerSaved,
    );
  }

  @override
  void dispose() {
    _tryText.dispose();
    super.dispose();
  }

  Future<void> _editPronunciation([Pronunciation? entry]) async {
    final result = await showDialog<_PronunciationDraft>(
      context: context,
      builder: (context) => _PronunciationDialog(entry: entry),
    );
    if (result == null || !mounted) return;
    await _run(
      () => result.delete
          ? widget.api.deletePronunciation(entry!.id)
          : widget.api.savePronunciation(
              id: entry?.id,
              phrase: result.phrase,
              spoken: result.spoken,
              active: result.active,
            ),
      context.l10n.answerSaved,
    );
    _trySpoken = null;
  }

  Future<void> _tryPronunciation() async {
    final text = _tryText.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final spoken = await widget.api.previewPronunciation(text);
      if (mounted) setState(() => _trySpoken = spoken);
    } catch (_) {
      if (mounted) {
        setState(() {
          _notice = context.l10n.teachingSaveError;
          _noticeIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final pending = _questions?.pending ?? 0;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(l10n.teaching, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(l10n.teachingIntro),
        const SizedBox(height: 4),
        Text(
          l10n.teachingPrivacyNote,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<_TeachingView>(
            segments: [
              ButtonSegment(
                value: _TeachingView.questions,
                icon: Badge(
                  isLabelVisible: pending > 0,
                  label: Text('$pending'),
                  child: const Icon(Icons.help_outline),
                ),
                label: Text(l10n.pendingQuestions),
              ),
              ButtonSegment(
                value: _TeachingView.lessons,
                icon: const Icon(Icons.school_outlined),
                label: Text(l10n.lessonsTab),
              ),
              ButtonSegment(
                value: _TeachingView.samples,
                icon: const Icon(Icons.record_voice_over_outlined),
                label: Text(l10n.styleSamplesTab),
              ),
              ButtonSegment(
                value: _TeachingView.pronunciation,
                icon: const Icon(Icons.spatial_audio_off_outlined),
                label: Text(l10n.pronunciationTab),
              ),
            ],
            selected: {_view},
            onSelectionChanged: (value) => setState(() => _view = value.first),
          ),
        ),
        const SizedBox(height: 16),
        if (_loading || _busy) const LinearProgressIndicator(),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _notice!,
                style: TextStyle(
                  color: _noticeIsError ? scheme.error : scheme.primary,
                ),
              ),
            ),
          ),
        if (_loadFailed && !_loading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              l10n.teachingLoadError,
              style: TextStyle(color: scheme.error),
            ),
          ),
        if (!_loading && !_loadFailed)
          ...switch (_view) {
            _TeachingView.questions => _questionList(context),
            _TeachingView.lessons => _lessonList(context),
            _TeachingView.samples => _sampleList(context),
            _TeachingView.pronunciation => _pronunciationList(context),
          },
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _loading || _busy ? null : _load,
            icon: const Icon(Icons.refresh),
            label: Text(l10n.refresh),
          ),
        ),
      ],
    );
  }

  List<Widget> _questionList(BuildContext context) {
    final l10n = context.l10n;
    final items = _questions?.items ?? const <Escalation>[];
    if (items.isEmpty) return [Text(l10n.noPendingQuestions)];
    return [
      for (final question in items)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.customerAsked,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 4),
                SelectableText(
                  question.question,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (question.reason != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    l10n.assistantReason(question.reason!),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy ? null : () => _answer(question),
                      icon: const Icon(Icons.school_outlined),
                      label: Text(l10n.saveAnswer),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _run(
                              () => widget.api.dismissEscalation(question.id),
                              null,
                            ),
                      child: Text(l10n.dismissQuestion),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ];
  }

  List<Widget> _lessonList(BuildContext context) {
    final l10n = context.l10n;
    final lessons = _lessons ?? const <DialectLesson>[];
    return [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          onPressed: _busy ? null : () => _editLesson(),
          icon: const Icon(Icons.add),
          label: Text(l10n.addLesson),
        ),
      ),
      const SizedBox(height: 12),
      if (lessons.isEmpty) Text(l10n.noLessons),
      for (final lesson in lessons)
        Card(
          child: ListTile(
            title: Text(lesson.phrase),
            subtitle: Text(switch (lesson.source) {
              'escalation' => '${lesson.guidance}\n${l10n.lessonFromQuestion}',
              'owner_chat' => '${lesson.guidance}\n${l10n.lessonFromChat}',
              'rule' => '${lesson.guidance}\n${l10n.lessonIsRule}',
              _ => lesson.guidance,
            }),
            isThreeLine: lesson.source != 'owner',
            trailing: Chip(
              label: Text(
                lesson.active ? l10n.lessonActive : l10n.lessonPaused,
              ),
            ),
            onTap: _busy ? null : () => _editLesson(lesson),
          ),
        ),
    ];
  }

  List<Widget> _sampleList(BuildContext context) {
    final l10n = context.l10n;
    final samples = _samples ?? const <StyleSample>[];
    return [
      Text(l10n.styleSamplesIntro),
      const SizedBox(height: 12),
      if (samples.isEmpty) Text(l10n.noStyleSamples),
      for (final sample in samples)
        Card(
          child: SwitchListTile(
            title: Text(sample.text),
            subtitle: Text(_moodName(sample.mood)),
            value: sample.active,
            onChanged: _busy
                ? null
                : (active) => _run(
                    () => widget.api.setSampleActive(sample.id, active: active),
                    null,
                  ),
          ),
        ),
    ];
  }

  List<Widget> _pronunciationList(BuildContext context) {
    final l10n = context.l10n;
    final entries = _pronunciations ?? const <Pronunciation>[];
    return [
      Text(l10n.pronunciationIntro),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('pronunciation-try'),
                controller: _tryText,
                maxLength: 300,
                decoration: InputDecoration(
                  labelText: l10n.pronunciationTestLabel,
                ),
                onSubmitted: (_) => _tryPronunciation(),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _tryPronunciation,
                  icon: const Icon(Icons.hearing_outlined),
                  label: Text(l10n.pronunciationTestButton),
                ),
              ),
              if (_trySpoken != null) ...[
                const SizedBox(height: 8),
                SelectableText(l10n.pronunciationTestResult(_trySpoken!)),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          onPressed: _busy ? null : () => _editPronunciation(),
          icon: const Icon(Icons.add),
          label: Text(l10n.addPronunciation),
        ),
      ),
      const SizedBox(height: 12),
      if (entries.isEmpty) Text(l10n.noPronunciations),
      for (final entry in entries)
        Card(
          child: ListTile(
            title: Text(entry.phrase),
            subtitle: Text(entry.spoken),
            trailing: Chip(
              label: Text(entry.active ? l10n.lessonActive : l10n.lessonPaused),
            ),
            onTap: _busy ? null : () => _editPronunciation(entry),
          ),
        ),
    ];
  }

  String _moodName(String mood) => switch (mood) {
    'sad' => context.l10n.moodSad,
    'happy' => context.l10n.moodHappy,
    'angry' => context.l10n.moodAngry,
    'worried' => context.l10n.moodWorried,
    _ => context.l10n.moodNeutral,
  };
}

class _AnswerDraft {
  const _AnswerDraft(this.answer, this.phrase, this.customerReply);
  final String answer;
  final String phrase;
  final String? customerReply;
}

class _AnswerDialog extends StatefulWidget {
  const _AnswerDialog({required this.question});
  final Escalation question;
  @override
  State<_AnswerDialog> createState() => _AnswerDialogState();
}

class _AnswerDialogState extends State<_AnswerDialog> {
  final _form = GlobalKey<FormState>();
  late final _phrase = TextEditingController(
    text: widget.question.question.length > 500
        ? widget.question.question.substring(0, 500)
        : widget.question.question,
  );
  final _answer = TextEditingController();
  final _reply = TextEditingController();
  bool _replyToCustomer = true;

  @override
  void dispose() {
    _phrase.dispose();
    _answer.dispose();
    _reply.dispose();
    super.dispose();
  }

  String? _required(String? text) => (text ?? '').trim().length < 2
      ? context.l10n.teachingFieldRequired
      : null;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.saveAnswer),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const ValueKey('lesson-phrase'),
                controller: _phrase,
                maxLength: 500,
                decoration: InputDecoration(labelText: l10n.lessonPhraseLabel),
                validator: _required,
              ),
              TextFormField(
                key: const ValueKey('lesson-answer'),
                controller: _answer,
                maxLength: 2000,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(labelText: l10n.answerForAssistant),
                validator: _required,
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _replyToCustomer,
                onChanged: (value) =>
                    setState(() => _replyToCustomer = value ?? false),
                title: Text(l10n.replyToCustomer),
              ),
              if (_replyToCustomer)
                TextFormField(
                  key: const ValueKey('customer-reply'),
                  controller: _reply,
                  maxLength: 2000,
                  minLines: 2,
                  maxLines: 5,
                  decoration: InputDecoration(
                    labelText: l10n.customerReplyLabel,
                    helperText: l10n.customerReplyNote,
                  ),
                  validator: _required,
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(
              context,
              _AnswerDraft(
                _answer.text.trim(),
                _phrase.text.trim(),
                _replyToCustomer ? _reply.text.trim() : null,
              ),
            );
          },
          child: Text(l10n.saveAnswer),
        ),
      ],
    );
  }
}

class _LessonDraft {
  const _LessonDraft(this.phrase, this.guidance, this.active);
  final String phrase;
  final String guidance;
  final bool active;
}

class _LessonDialog extends StatefulWidget {
  const _LessonDialog({this.lesson});
  final DialectLesson? lesson;
  @override
  State<_LessonDialog> createState() => _LessonDialogState();
}

class _LessonDialogState extends State<_LessonDialog> {
  final _form = GlobalKey<FormState>();
  late final _phrase = TextEditingController(text: widget.lesson?.phrase);
  late final _guidance = TextEditingController(text: widget.lesson?.guidance);
  late bool _active = widget.lesson?.active ?? true;

  @override
  void dispose() {
    _phrase.dispose();
    _guidance.dispose();
    super.dispose();
  }

  String? _required(String? text) => (text ?? '').trim().length < 2
      ? context.l10n.teachingFieldRequired
      : null;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.lesson == null ? l10n.addLesson : l10n.editLesson),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const ValueKey('lesson-phrase'),
                controller: _phrase,
                maxLength: 500,
                decoration: InputDecoration(labelText: l10n.lessonPhraseLabel),
                validator: _required,
              ),
              TextFormField(
                key: const ValueKey('lesson-answer'),
                controller: _guidance,
                maxLength: 2000,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(labelText: l10n.answerForAssistant),
                validator: _required,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _active,
                onChanged: (value) => setState(() => _active = value),
                title: Text(_active ? l10n.lessonActive : l10n.lessonPaused),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(
              context,
              _LessonDraft(_phrase.text.trim(), _guidance.text.trim(), _active),
            );
          },
          child: Text(l10n.saveLesson),
        ),
      ],
    );
  }
}

class _PronunciationDraft {
  const _PronunciationDraft(
    this.phrase,
    this.spoken,
    this.active, {
    this.delete = false,
  });
  final String phrase;
  final String spoken;
  final bool active;
  final bool delete;
}

class _PronunciationDialog extends StatefulWidget {
  const _PronunciationDialog({this.entry});
  final Pronunciation? entry;
  @override
  State<_PronunciationDialog> createState() => _PronunciationDialogState();
}

class _PronunciationDialogState extends State<_PronunciationDialog> {
  final _form = GlobalKey<FormState>();
  late final _phrase = TextEditingController(text: widget.entry?.phrase);
  late final _spoken = TextEditingController(text: widget.entry?.spoken);
  late bool _active = widget.entry?.active ?? true;

  @override
  void dispose() {
    _phrase.dispose();
    _spoken.dispose();
    super.dispose();
  }

  String? _required(String? text) =>
      (text ?? '').trim().isEmpty ? context.l10n.pronunciationRequired : null;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final entry = widget.entry;
    return AlertDialog(
      title: Text(
        entry == null ? l10n.addPronunciation : l10n.editPronunciation,
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const ValueKey('pronunciation-phrase'),
                controller: _phrase,
                maxLength: 120,
                decoration: InputDecoration(
                  labelText: l10n.pronunciationPhraseLabel,
                ),
                validator: _required,
              ),
              TextFormField(
                key: const ValueKey('pronunciation-spoken'),
                controller: _spoken,
                maxLength: 240,
                decoration: InputDecoration(
                  labelText: l10n.pronunciationSpokenLabel,
                ),
                validator: _required,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _active,
                onChanged: (value) => setState(() => _active = value),
                title: Text(_active ? l10n.lessonActive : l10n.lessonPaused),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (entry != null)
          TextButton(
            onPressed: () => Navigator.pop(
              context,
              _PronunciationDraft(
                entry.phrase,
                entry.spoken,
                entry.active,
                delete: true,
              ),
            ),
            child: Text(l10n.deletePronunciation),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(
              context,
              _PronunciationDraft(
                _phrase.text.trim(),
                _spoken.text.trim(),
                _active,
              ),
            );
          },
          child: Text(l10n.saveLesson),
        ),
      ],
    );
  }
}
