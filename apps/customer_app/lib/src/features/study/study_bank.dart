import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'quiz_screen.dart';
import 'study_common.dart';

const _bankGrades = [
  ('sec3', 'الشهادة الثانوية', 'Secondary certificate'),
  ('prep', 'الشهادة الإعدادية', 'Middle certificate'),
];

const _tracks = [
  ('science', 'علمي', 'Science'),
  ('literary', 'أدبي', 'Literary'),
];

const _sessions = [
  ('first', 'الدور الأول', 'First session'),
  ('second', 'الدور الثاني', 'Second session'),
];

/// «بنك امتحانات الشهادة»: real past papers, checked by ChatFlex before they
/// show. Solve any question with the tutor, or take a new exam in its style.
class BankScreen extends StatefulWidget {
  const BankScreen({
    super.key,
    required this.api,
    required this.onExplain,
    this.grade,
    this.onSubscribe,
  });

  final ChatFlexApiClient api;
  final String? grade;
  final VoidCallback? onSubscribe;
  final void Function(StudyChatRequest request) onExplain;

  @override
  State<BankScreen> createState() => _BankScreenState();
}

class _BankScreenState extends State<BankScreen> {
  late String _grade = widget.grade == 'prep' ? 'prep' : 'sec3';
  String? _subject;
  List<Map<String, dynamic>>? _papers;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.study(
        'GET',
        '/bank?grade=$_grade${_subject == null ? '' : '&subject=$_subject'}',
      ) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _papers = (data['papers'] as List).cast<Map<String, dynamic>>();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _filter({String? grade, String? subject, bool clearSubject = false}) {
    setState(() {
      if (grade != null) _grade = grade;
      if (subject != null || clearSubject) _subject = subject;
      _papers = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final papers = _papers;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'بنك امتحانات الشهادة', 'Past exam bank')),
      ),
      body: RefreshIndicator(
        color: ChatFlexColors.orange,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SegmentedButton<String>(
              segments: [
                for (final g in _bankGrades)
                  ButtonSegment(
                    value: g.$1,
                    label: Text(tr(context, g.$2, g.$3)),
                  ),
              ],
              selected: {_grade},
              onSelectionChanged: (s) => _filter(grade: s.first),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(tr(context, 'كل المواد', 'All subjects')),
                      selected: _subject == null,
                      onSelected: (_) => _filter(clearSubject: true),
                    ),
                  ),
                  for (final s in StudySubject.all.take(12))
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        avatar: Icon(s.icon, size: 16, color: s.color),
                        label: Text(s.name(context)),
                        selected: _subject == s.id,
                        onSelected: (_) => _filter(subject: s.id),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              tr(
                context,
                'امتحانات حقيقية من سنين فاتت، منقولة من نسخ رسمية وتراجعت قبل ما تنزل. اضغط على أي سؤال ونحلّوه مع بعض.',
                'Real past papers from official copies, checked before publishing.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            if (_error != null && papers == null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  studyError(context, _error!),
                  textAlign: TextAlign.center,
                ),
              )
            else if (papers == null)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (papers.isEmpty)
              Padding(
                key: const ValueKey('bank-empty'),
                padding: const EdgeInsets.all(28),
                child: Column(
                  children: [
                    const Icon(
                      Icons.inventory_2_outlined,
                      size: 48,
                      color: ChatFlexColors.orange,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tr(
                        context,
                        'لسه ما نزلناش امتحانات للاختيار هذا. نزيدوا فيهم أول بأول.',
                        'No papers here yet. We add more all the time.',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else
              for (final p in papers) _paperCard(context, p),
          ],
        ),
      ),
    );
  }

  Widget _paperCard(BuildContext context, Map<String, dynamic> p) {
    final subject = StudySubject.of(p['subject'] as String?);
    final best = p['best'] as num?;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        key: ValueKey('bank-paper-${p['id']}'),
        leading: CircleAvatar(
          backgroundColor: subject.color.withValues(alpha: .15),
          child: Icon(subject.icon, color: subject.color),
        ),
        title: Text(
          p['title'] as String? ?? '',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            tr(
              context,
              '${p['questions_count']} سؤال',
              '${p['questions_count']} questions',
            ),
            if (best != null) tr(context, 'أحسن درجة: $best%', 'Best: $best%'),
          ].join(' · '),
        ),
        trailing: const Icon(Icons.chevron_left_rounded),
        onTap: () async {
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => BankPaperScreen(
                api: widget.api,
                paperId: p['id'] as int,
                grade: widget.grade,
                onSubscribe: widget.onSubscribe,
                onExplain: widget.onExplain,
              ),
            ),
          );
          _load();
        },
      ),
    );
  }
}

class BankPaperScreen extends StatefulWidget {
  const BankPaperScreen({
    super.key,
    required this.api,
    required this.paperId,
    required this.onExplain,
    this.grade,
    this.onSubscribe,
  });

  final ChatFlexApiClient api;
  final int paperId;
  final String? grade;
  final VoidCallback? onSubscribe;
  final void Function(StudyChatRequest request) onExplain;

  @override
  State<BankPaperScreen> createState() => _BankPaperScreenState();
}

class _BankPaperScreenState extends State<BankPaperScreen> {
  Map<String, dynamic>? _paper;
  Object? _error;

  @override
  void initState() {
    super.initState();
    widget.api
        .study('GET', '/bank/${widget.paperId}')
        .then(
          (p) {
            if (mounted) setState(() => _paper = p as Map<String, dynamic>);
          },
          onError: (Object e) {
            if (mounted) setState(() => _error = e);
          },
        );
  }

  void _solve(String question) {
    final paper = _paper!;
    final subject = StudySubject.of(paper['subject'] as String?);
    widget.onExplain(
      StudyChatRequest(
        subject: subject.id,
        subjectName: subject.name(context),
        grade: paper['grade'] as String?,
        prompt:
            'هذا سؤال من امتحان ${paper['title']}. حلّه معايا خطوة بخطوة:\n$question',
      ),
    );
  }

  void _practice() {
    final paper = _paper!;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => QuizFlow(
          api: widget.api,
          subject: paper['subject'] as String,
          grade: paper['grade'] as String?,
          bankPaperId: paper['id'] as int,
          noteTitle: paper['title'] as String?,
          onSubscribe: widget.onSubscribe,
          onExplain: widget.onExplain,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final paper = _paper;
    final questions = ((paper?['questions'] as List?) ?? const [])
        .cast<String>();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          paper?['title'] as String? ?? tr(context, 'الامتحان', 'Paper'),
        ),
      ),
      bottomNavigationBar: paper == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  key: const ValueKey('bank-practice'),
                  onPressed: _practice,
                  icon: const Icon(Icons.quiz_rounded),
                  label: Text(
                    tr(
                      context,
                      'امتحن روحك على نمطه (أسئلة جديدة)',
                      'New exam in its style',
                    ),
                  ),
                ),
              ),
            ),
      body: _error != null
          ? Center(child: Text(studyError(context, _error!)))
          : paper == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.verified_rounded,
                      size: 18,
                      color: Color(0xFF10B981),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tr(
                          context,
                          'المصدر: ${paper['source']}',
                          'Source: ${paper['source']}',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < questions.length; i++)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr(context, 'سؤال ${i + 1}', 'Question ${i + 1}'),
                            style: const TextStyle(
                              color: ChatFlexColors.orange,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(questions[i]),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton.icon(
                              key: ValueKey('bank-solve-$i'),
                              onPressed: () => _solve(questions[i]),
                              icon: const Icon(Icons.lightbulb_outline),
                              label: Text(
                                tr(context, 'حلّها معايا', 'Solve with me'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Owner: add real papers, fix the copied questions, publish.
class OwnerBankScreen extends StatefulWidget {
  const OwnerBankScreen({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<OwnerBankScreen> createState() => _OwnerBankScreenState();
}

class _OwnerBankScreenState extends State<OwnerBankScreen> {
  List<Map<String, dynamic>>? _papers;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await widget.api.study('GET', '/admin/bank') as List;
      if (mounted) {
        setState(() => _papers = list.cast<Map<String, dynamic>>());
      }
    } catch (_) {}
  }

  Future<void> _edit(int id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _OwnerPaperEditor(api: widget.api, paperId: id),
      ),
    );
    _load();
  }

  Future<void> _add() async {
    final id = await Navigator.of(context).push<int>(
      MaterialPageRoute(builder: (_) => _OwnerPaperAdd(api: widget.api)),
    );
    if (id != null && mounted) await _edit(id);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final papers = _papers;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'إدارة بنك الامتحانات', 'Manage exam bank')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('owner-bank-add'),
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(tr(context, 'ورقة جديدة', 'New paper')),
      ),
      body: papers == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                Text(
                  tr(
                    context,
                    'زيد بس امتحانات حقيقية من نسخ رسمية ولا من أساتذة، واكتب المصدر. راجع الأسئلة قبل ما تنشر.',
                    'Only real papers from official or teacher copies.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                for (final p in papers)
                  Card(
                    child: ListTile(
                      title: Text(p['title'] as String? ?? ''),
                      subtitle: Text(p['source'] as String? ?? ''),
                      trailing: Chip(
                        label: Text(
                          p['status'] == 'published'
                              ? tr(context, 'منشورة', 'Live')
                              : tr(context, 'مسودة', 'Draft'),
                        ),
                      ),
                      onTap: () => _edit(p['id'] as int),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _OwnerPaperAdd extends StatefulWidget {
  const _OwnerPaperAdd({required this.api});

  final ChatFlexApiClient api;

  @override
  State<_OwnerPaperAdd> createState() => _OwnerPaperAddState();
}

class _OwnerPaperAddState extends State<_OwnerPaperAdd> {
  final _source = TextEditingController();
  final _text = TextEditingController();
  String _subject = 'math';
  String _grade = 'sec3';
  String? _track = 'science';
  String _session = 'first';
  int _year = DateTime.now().year - 1;
  final List<Uint8List> _photos = [];
  ({Uint8List bytes, String name})? _document;
  bool _working = false;

  @override
  void dispose() {
    _source.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _addPhotos() async {
    try {
      final files = await ImagePicker().pickMultiImage(
        maxWidth: 2000,
        maxHeight: 2000,
        imageQuality: 85,
        limit: 8,
      );
      final bytes = [for (final f in files) await f.readAsBytes()];
      if (mounted)
        setState(() => _photos.addAll(bytes.take(8 - _photos.length)));
    } catch (_) {}
  }

  Future<void> _addDocument() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'docx', 'txt'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => _document = (bytes: bytes, name: file.name));
    } catch (_) {}
  }

  Future<void> _save() async {
    if (_source.text.trim().length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(context, 'اكتب مصدر الورقة.', 'Write where it came from.'),
          ),
        ),
      );
      return;
    }
    setState(() => _working = true);
    try {
      final paper = await widget.api.studyAddBankPaper(
        subject: _subject,
        grade: _grade,
        track: _grade == 'sec3' ? _track : null,
        year: _year,
        session: _session,
        source: _source.text.trim(),
        photos: _photos,
        text: _text.text,
        document: _document?.bytes,
        documentName: _document?.name,
      );
      if (mounted) Navigator.pop(context, paper['id'] as int);
    } catch (e) {
      if (!mounted) return;
      setState(() => _working = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(studyError(context, e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final years = [for (var y = DateTime.now().year; y >= 2005; y--) y];
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'ورقة امتحان', 'Exam paper'))),
      body: _working
          ? StudyWorking(
              hints: [
                tr(context, 'نقروا الورقة…', 'Reading the paper…'),
                tr(
                  context,
                  'ننقلوا الأسئلة زي ما هي…',
                  'Copying the questions…',
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SubjectChips(
                  selected: _subject,
                  onPick: (s) => setState(() => _subject = s),
                ),
                const SizedBox(height: 14),
                SegmentedButton<String>(
                  segments: [
                    for (final g in _bankGrades)
                      ButtonSegment(
                        value: g.$1,
                        label: Text(tr(context, g.$2, g.$3)),
                      ),
                  ],
                  selected: {_grade},
                  onSelectionChanged: (s) => setState(() => _grade = s.first),
                ),
                if (_grade == 'sec3') ...[
                  const SizedBox(height: 10),
                  SegmentedButton<String>(
                    segments: [
                      for (final t in _tracks)
                        ButtonSegment(
                          value: t.$1,
                          label: Text(tr(context, t.$2, t.$3)),
                        ),
                    ],
                    selected: {?_track},
                    emptySelectionAllowed: true,
                    onSelectionChanged: (s) =>
                        setState(() => _track = s.isEmpty ? null : s.first),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _year,
                        decoration: InputDecoration(
                          labelText: tr(context, 'السنة', 'Year'),
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          for (final y in years)
                            DropdownMenuItem(value: y, child: Text('$y')),
                        ],
                        onChanged: (y) => setState(() => _year = y ?? _year),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _session,
                        decoration: InputDecoration(
                          labelText: tr(context, 'الدور', 'Session'),
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          for (final s in _sessions)
                            DropdownMenuItem(
                              value: s.$1,
                              child: Text(tr(context, s.$2, s.$3)),
                            ),
                        ],
                        onChanged: (s) =>
                            setState(() => _session = s ?? _session),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('owner-bank-source'),
                  controller: _source,
                  maxLength: 300,
                  decoration: InputDecoration(
                    labelText: tr(context, 'المصدر', 'Source'),
                    hintText: tr(
                      context,
                      'مثلاً: نسخة وزارة التربية والتعليم الرسمية',
                      'e.g. official ministry copy',
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _addPhotos,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: Text(
                        _photos.isEmpty
                            ? tr(context, 'صور الورقة', 'Photos')
                            : tr(
                                context,
                                '${_photos.length} صور',
                                '${_photos.length} photos',
                              ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _addDocument,
                      icon: const Icon(Icons.attach_file),
                      label: Text(_document?.name ?? 'PDF / Word'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('owner-bank-text'),
                  controller: _text,
                  minLines: 4,
                  maxLines: 10,
                  decoration: InputDecoration(
                    labelText: tr(
                      context,
                      'ولا الصق نص الأسئلة',
                      'Or paste the questions',
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('owner-bank-save'),
                  onPressed: _save,
                  child: Text(
                    tr(
                      context,
                      'انقل الأسئلة كمسودة',
                      'Copy questions as draft',
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _OwnerPaperEditor extends StatefulWidget {
  const _OwnerPaperEditor({required this.api, required this.paperId});

  final ChatFlexApiClient api;
  final int paperId;

  @override
  State<_OwnerPaperEditor> createState() => _OwnerPaperEditorState();
}

class _OwnerPaperEditorState extends State<_OwnerPaperEditor> {
  Map<String, dynamic>? _paper;
  List<TextEditingController> _questions = [];

  @override
  void initState() {
    super.initState();
    widget.api.study('GET', '/admin/bank/${widget.paperId}').then((p) {
      if (!mounted) return;
      final paper = p as Map<String, dynamic>;
      setState(() {
        _paper = paper;
        _questions = [
          for (final q in (paper['questions'] as List).cast<String>())
            TextEditingController(text: q),
        ];
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    for (final c in _questions) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(String status) async {
    final questions = [
      for (final c in _questions)
        if (c.text.trim().length >= 3) c.text.trim(),
    ];
    try {
      await widget.api.study(
        'PATCH',
        '/admin/bank/${widget.paperId}',
        body: {'questions': questions, 'status': status},
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(studyError(context, e))));
      }
    }
  }

  Future<void> _delete() async {
    await widget.api.study('DELETE', '/admin/bank/${widget.paperId}');
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final paper = _paper;
    return Scaffold(
      appBar: AppBar(
        title: Text(paper?['title'] as String? ?? ''),
        actions: [
          IconButton(
            tooltip: tr(context, 'امسح', 'Delete'),
            onPressed: paper == null ? null : _delete,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      bottomNavigationBar: paper == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _save('draft'),
                        child: Text(tr(context, 'خليها مسودة', 'Keep draft')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('owner-bank-publish'),
                        onPressed: () => _save('published'),
                        child: Text(tr(context, 'راجعتها، انشر', 'Publish')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      body: paper == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  tr(
                    context,
                    'قارن كل سؤال بالورقة الأصلية وصلّح أي غلطة في النقل.',
                    'Compare each question with the original.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                for (var i = 0; i < _questions.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: _questions[i],
                      minLines: 1,
                      maxLines: 8,
                      decoration: InputDecoration(
                        labelText: tr(context, 'سؤال ${i + 1}', 'Q${i + 1}'),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () =>
                              setState(() => _questions.removeAt(i).dispose()),
                        ),
                      ),
                    ),
                  ),
                TextButton.icon(
                  onPressed: () =>
                      setState(() => _questions.add(TextEditingController())),
                  icon: const Icon(Icons.add),
                  label: Text(tr(context, 'زيد سؤال', 'Add question')),
                ),
              ],
            ),
    );
  }
}
