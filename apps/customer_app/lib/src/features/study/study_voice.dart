import 'dart:async';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../voice/device_voice.dart';
import '../voice/voice_session.dart';
import 'study_common.dart';

String _plain(String text) => text
    .replaceAll(RegExp('[ًٌٍَُِّْـ]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .toLowerCase()
    .trim();

/// Which choice a spoken answer means: a letter («ب», «باء»), an order («الثاني»),
/// «صح/غلط», or the words of a choice. Null when it can't tell.
int? matchSpokenAnswer(String heard, List<String> choices) {
  final said = _plain(heard);
  if (said.isEmpty) return null;
  final words = said.split(RegExp(r'\s+'));
  const letters = [
    ['ا', 'الف', 'a'],
    ['ب', 'باء', 'با', 'بي', 'b'],
    ['ج', 'جيم', 'c'],
    ['د', 'دال', 'd'],
    ['ه', 'هاء', 'e'],
  ];
  const orders = [
    ['الاول', 'اول', 'واحد', '1'],
    ['الثاني', 'ثاني', 'اثنين', 'زوز', '2'],
    ['الثالث', 'ثالث', 'ثلاثه', '3'],
    ['الرابع', 'رابع', 'اربعه', '4'],
    ['الخامس', 'خامس', 'خمسه', '5'],
  ];
  if (choices.length == 2) {
    final first = _plain(choices[0]);
    if (first == 'صح' || first == 'صحيح') {
      if (words.any((w) => ['صح', 'صحيح', 'صحيحه', 'ايوه', 'نعم'].contains(w)))
        return 0;
      if (words.any((w) => ['غلط', 'خطا', 'خاطئ', 'خاطئه', 'لا'].contains(w)))
        return 1;
    }
  }
  // The words of a choice win over a lone letter (a choice may itself be «ب»).
  for (var i = 0; i < choices.length; i++) {
    final choice = _plain(choices[i]);
    if (choice.length > 2 && said.contains(choice)) return i;
  }
  for (var i = 0; i < choices.length && i < letters.length; i++) {
    if (words.any(letters[i].contains) || words.any(orders[i].contains))
      return i;
  }
  for (var i = 0; i < choices.length; i++) {
    if (_plain(choices[i]) == said) return i;
  }
  return null;
}

/// «المذاكرة بالصوت»: an oral exam (the octopus reads each question, the
/// student answers by voice) and summaries read aloud like a podcast.
class VoiceStudyScreen extends StatefulWidget {
  const VoiceStudyScreen({
    super.key,
    required this.api,
    required this.subject,
    this.grade,
    this.onSubscribe,
    @visibleForTesting this.voice,
  });

  final ChatFlexApiClient api;
  final String subject;
  final String? grade;
  final VoidCallback? onSubscribe;
  final VoiceDevice? voice;

  @override
  State<VoiceStudyScreen> createState() => _VoiceStudyScreenState();
}

enum _Oral { setup, preparing, asking, listening, done }

class _VoiceStudyScreenState extends State<VoiceStudyScreen> {
  late final VoiceDevice _voice = widget.voice ?? DeviceVoice.instance;
  late String _subject = widget.subject;
  final _topic = TextEditingController();
  _Oral _stage = _Oral.setup;
  Map<String, dynamic>? _quiz;
  List<int?> _answers = [];
  int _index = 0;
  String _heard = '';
  String? _locale;
  bool _closed = false;
  List<Map<String, dynamic>> _notes = const [];
  int? _reading;

  @override
  void initState() {
    super.initState();
    widget.api.studyOverview().then((data) {
      if (mounted) {
        setState(
          () => _notes = ((data['notes'] as List?) ?? const [])
              .cast<Map<String, dynamic>>(),
        );
      }
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _closed = true;
    _topic.dispose();
    unawaited(_voice.stopSpeaking());
    unawaited(_voice.cancelListening());
    super.dispose();
  }

  List<Map<String, dynamic>> get _questions =>
      ((_quiz?['questions'] as List?) ?? const []).cast<Map<String, dynamic>>();

  Future<void> _say(String text) async {
    if (_closed) return;
    try {
      await _voice.speak(text, 'ar', () {});
    } catch (_) {}
  }

  Future<void> _start() async {
    if (_topic.text.trim().length < 2) return;
    setState(() => _stage = _Oral.preparing);
    try {
      final locales = await _voice.initialize();
      _locale = VoiceSession.localeFor(locales, 'ar');
      final quiz = await widget.api.studyCreateQuiz(
        subject: _subject,
        grade: widget.grade,
        topic: _topic.text,
        count: 5,
      );
      if (!mounted) return;
      setState(() {
        _quiz = quiz;
        _answers = List<int?>.filled(quiz['total'] as int, null);
        _index = 0;
      });
      await _say(
        tr(
          context,
          'يلا نبدو. جاوبني بالحرف ولا بالجواب نفسه.',
          "Let's start. Answer with the letter or the answer.",
        ),
      );
      await _ask();
    } catch (e) {
      if (!mounted) return;
      setState(() => _stage = _Oral.setup);
      final data = e is DioException ? e.response?.data : null;
      if (data is Map && data['upgrade'] == true) widget.onSubscribe?.call();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(studyError(context, e))));
    }
  }

  Future<void> _ask() async {
    if (_closed || !mounted) return;
    final q = _questions[_index];
    final choices = (q['choices'] as List).cast<String>();
    const letters = ['أ', 'ب', 'ج', 'د', 'هـ'];
    setState(() => (_stage = _Oral.asking, _heard = ''));
    await _say(
      'السؤال ${_index + 1}. ${q['q']}. '
      '${[for (var i = 0; i < choices.length; i++) '${letters[i]}: ${choices[i]}'].join('. ')}.',
    );
    await _listen();
  }

  Future<void> _listen() async {
    if (_closed || !mounted) return;
    setState(() => _stage = _Oral.listening);
    final finished = Completer<void>();
    try {
      await _voice.listen(
        locale: _locale ?? 'ar',
        onResult: (text, isFinal) {
          if (mounted) setState(() => _heard = text);
          if (isFinal && !finished.isCompleted) finished.complete();
        },
        onLevel: (_) {},
        onDone: () => finished.isCompleted ? null : finished.complete(),
        onError: () => finished.isCompleted ? null : finished.complete(),
      );
    } catch (_) {
      if (!finished.isCompleted) finished.complete();
    }
    await finished.future;
    if (_closed || !mounted) return;
    final choices = (_questions[_index]['choices'] as List).cast<String>();
    final picked = matchSpokenAnswer(_heard, choices);
    if (picked == null) {
      await _say(
        tr(
          context,
          'ما فهمتكش، عاود قول الحرف.',
          "I didn't catch that, say the letter again.",
        ),
      );
      return _listen();
    }
    _answers[_index] = picked;
    await _say(tr(context, 'تمام.', 'OK.'));
    if (_index < _questions.length - 1) {
      setState(() => _index++);
      return _ask();
    }
    await _finish();
  }

  Future<void> _finish() async {
    try {
      final marked = await widget.api.studySubmitQuiz(
        _quiz!['id'] as int,
        _answers,
      );
      if (!mounted) return;
      setState(() => (_quiz = marked, _stage = _Oral.done));
      await _say(
        tr(
          context,
          'خلصنا! جبت ${marked['score']} من ${marked['total']}. ${(marked['score'] as int) * 2 >= (marked['total'] as int) ? 'عفارم عليك!' : 'ولا يهمك، راجع الشرح وعاود.'}',
          'Done! You got ${marked['score']} of ${marked['total']}.',
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(studyError(context, e))));
      }
    }
  }

  /// «اسمعلي الملخص»: the lesson read aloud, point by point.
  Future<void> _listenToNote(int id) async {
    if (_reading == id) {
      await _voice.stopSpeaking();
      if (mounted) setState(() => _reading = null);
      return;
    }
    await _voice.stopSpeaking();
    setState(() => _reading = id);
    try {
      final note = await widget.api.studyNote(id);
      final points = ((note['points'] as List?) ?? const []).cast<String>();
      await _say(
        'درس ${note['title']}. ${note['summary'] ?? ''}. أهم النقاط: ${points.join('. ')}. ${note['tip'] ?? ''}',
      );
    } catch (_) {}
    if (mounted && _reading == id) setState(() => _reading = null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'المذاكرة بالصوت 🎧', 'Study by voice 🎧')),
      ),
      body: SafeArea(
        child: switch (_stage) {
          _Oral.setup => _setup(context),
          _Oral.preparing => StudyWorking(
            hints: [
              tr(context, 'نجهزلك أسئلة شفهية…', 'Preparing oral questions…'),
            ],
          ),
          _Oral.asking || _Oral.listening => _oral(context),
          _Oral.done => _done(context),
        },
      ),
    );
  }

  Widget _setup(BuildContext context) {
    final title = Theme.of(context).textTheme.titleMedium;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(tr(context, '🎤 امتحان شفهي', '🎤 Oral exam'), style: title),
        const SizedBox(height: 6),
        Text(
          tr(
            context,
            'الأخطبوط يقرالك 5 أسئلة وانت تجاوب بصوتك. تنفع وانت ماشي ولا في السيارة.'
                .called,
            'The octopus reads 5 questions; you answer out loud.',
          ),
        ),
        const SizedBox(height: 12),
        SubjectChips(
          selected: _subject,
          onPick: (s) => setState(() => _subject = s),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('oral-topic'),
          controller: _topic,
          decoration: InputDecoration(
            hintText: tr(context, 'الدرس ولا الموضوع', 'Lesson or topic'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('oral-start'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            backgroundColor: ChatFlexColors.orange,
          ),
          onPressed: _start,
          icon: const Icon(Icons.mic_rounded),
          label: Text(
            tr(context, 'ابدا الامتحان الشفهي', 'Start the oral exam'),
          ),
        ),
        const SizedBox(height: 28),
        Text(
          tr(context, '🎧 اسمعلي ملخصاتي', '🎧 Listen to my summaries'),
          style: title,
        ),
        const SizedBox(height: 6),
        if (_notes.isEmpty)
          Text(
            tr(
              context,
              'لخّص ملزمة أول وتلقاها هنا.',
              'Summarize notes first.',
            ),
          )
        else
          for (final note in _notes)
            Card(
              child: ListTile(
                key: ValueKey('listen-${note['id']}'),
                leading: Icon(
                  _reading == note['id']
                      ? Icons.stop_circle_rounded
                      : Icons.play_circle_fill_rounded,
                  color: ChatFlexColors.orange,
                  size: 32,
                ),
                title: Text(note['title'] as String? ?? ''),
                subtitle: Text(
                  StudySubject.of(note['subject'] as String?).name(context),
                ),
                onTap: () => _listenToNote(note['id'] as int),
              ),
            ),
      ],
    );
  }

  Widget _oral(BuildContext context) {
    final q = _questions[_index];
    final choices = (q['choices'] as List).cast<String>();
    const letters = ['أ', 'ب', 'ج', 'د', 'هـ'];
    final listening = _stage == _Oral.listening;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          LinearProgressIndicator(
            value: (_index + 1) / _questions.length,
            minHeight: 6,
            borderRadius: BorderRadius.circular(6),
            color: ChatFlexColors.orange,
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: 130,
            height: 130,
            child: OctopusCharacter(
              mood: listening ? OctopusMood.listening : OctopusMood.speaking,
              mouth: () => _voice.mouth,
              size: 130,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            q['q'] as String,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < choices.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '${letters[i]}) ${choices[i]}',
                style: const TextStyle(fontSize: 16),
              ),
            ),
          const Spacer(),
          Text(
            listening
                ? (_heard.isEmpty
                      ? tr(context, '🎙️ قاعد نسمعك…', '🎙️ Listening…')
                      : '🎙️ $_heard')
                : tr(context, '🔊 اسمع السؤال…', '🔊 Listen…'),
            key: const ValueKey('oral-status'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (var i = 0; i < choices.length; i++)
                OutlinedButton(
                  onPressed: listening
                      ? () {
                          _heard = letters[i];
                          unawaited(_voice.stopListening());
                        }
                      : null,
                  child: Text(letters[i]),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _done(BuildContext context) {
    final questions = _questions;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          '${_quiz?['score']}/${_quiz?['total']}',
          key: const ValueKey('oral-score'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 12),
        for (final q in questions)
          Card(
            child: ListTile(
              leading: Icon(
                q['chosen'] == q['answer']
                    ? Icons.check_circle_rounded
                    : Icons.cancel_rounded,
                color: q['chosen'] == q['answer']
                    ? const Color(0xFF22A06B)
                    : const Color(0xFFE11D48),
              ),
              title: Text(q['q'] as String),
              subtitle: Text('💡 ${q['explain'] ?? ''}'),
            ),
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => setState(() => _stage = _Oral.setup),
          child: Text(tr(context, 'امتحان شفهي ثاني', 'Another oral exam')),
        ),
      ],
    );
  }
}
