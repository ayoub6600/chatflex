import 'dart:math' as math;
import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'quiz_screen.dart';
import 'study_common.dart';

/// «لخّصلي الملزمة»: photos of pages (up to 6), a PDF/Word file or pasted
/// text become a summary with key points, terms and flash cards.
class NoteCreateScreen extends StatefulWidget {
  const NoteCreateScreen({
    super.key,
    required this.api,
    required this.subject,
    required this.onExplain,
    this.grade,
    this.onSubscribe,
    @visibleForTesting this.pickPhotos,
  });

  final ChatFlexApiClient api;
  final String subject;
  final String? grade;
  final VoidCallback? onSubscribe;
  final void Function(StudyChatRequest request) onExplain;

  /// Tests hand in pages instead of opening the camera or gallery.
  final Future<List<Uint8List>> Function(bool camera)? pickPhotos;

  @override
  State<NoteCreateScreen> createState() => _NoteCreateScreenState();
}

class _NoteCreateScreenState extends State<NoteCreateScreen> {
  static const _maxPhotos = 6;
  final _text = TextEditingController();
  late String _subject = widget.subject;
  final _photos = <Uint8List>[];
  ({Uint8List bytes, String name})? _document;
  bool _working = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<List<Uint8List>> _pick(bool camera) async {
    if (widget.pickPhotos != null) return widget.pickPhotos!(camera);
    final picker = ImagePicker();
    if (camera) {
      final file = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1800,
        maxHeight: 1800,
        imageQuality: 82,
      );
      return file == null ? const [] : [await file.readAsBytes()];
    }
    final files = await picker.pickMultiImage(
      maxWidth: 1800,
      maxHeight: 1800,
      imageQuality: 82,
      limit: _maxPhotos,
    );
    return [for (final f in files) await f.readAsBytes()];
  }

  Future<void> _addPhotos(bool camera) async {
    try {
      final picked = await _pick(camera);
      if (!mounted || picked.isEmpty) return;
      setState(() {
        _photos.addAll(picked.take(_maxPhotos - _photos.length));
      });
    } catch (_) {}
  }

  Future<void> _addDocument() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'docx', 'txt'],
      );
      if (file == null) return;
      final length = await file.length();
      if (length == null || length > 10 * 1024 * 1024) return;
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => _document = (bytes: bytes, name: file.name));
    } catch (_) {}
  }

  bool get _ready =>
      _photos.isNotEmpty || _document != null || _text.text.trim().length >= 40;

  Future<void> _summarize() async {
    if (!_ready) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              context,
              'صوّر الصفحات ولا اختار ملف ولا الصق نص الدرس.',
              'Add photos, a file or the lesson text.',
            ),
          ),
        ),
      );
      return;
    }
    StudyPrefs.save(subject: _subject);
    setState(() => _working = true);
    try {
      final note = await widget.api.studyCreateNote(
        subject: _subject,
        grade: widget.grade,
        photos: _photos,
        text: _text.text,
        document: _document?.bytes,
        documentName: _document?.name,
      );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => NoteScreen(
            api: widget.api,
            noteId: note['id'] as int,
            initial: note,
            grade: widget.grade,
            onSubscribe: widget.onSubscribe,
            onExplain: widget.onExplain,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _working = false);
      final data = e is DioException ? e.response?.data : null;
      if (data is Map && data['upgrade'] == true) widget.onSubscribe?.call();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(studyError(context, e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'لخّصلي الملزمة', 'Summarize notes')),
      ),
      body: SafeArea(
        child: _working
            ? StudyWorking(
                hints: [
                  tr(context, 'نقرا في الصفحات… 📖', 'Reading the pages… 📖'),
                  tr(
                    context,
                    'نطلّع المهم والقوانين ✍️',
                    'Pulling out key points ✍️',
                  ),
                  tr(
                    context,
                    'نجهزلك بطاقات المراجعة 🃏',
                    'Making flash cards 🃏',
                  ),
                  tr(context, 'شوية بس وتكون جاهزة ⏳', 'Almost ready ⏳'),
                ],
              )
            : ListView(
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
                      'صور الصفحات (لين $_maxPhotos)',
                      'Page photos (up to $_maxPhotos)',
                    ),
                    style: title,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (var i = 0; i < _photos.length; i++)
                        Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.memory(
                                _photos[i],
                                width: 92,
                                height: 120,
                                fit: BoxFit.cover,
                              ),
                            ),
                            PositionedDirectional(
                              top: 2,
                              end: 2,
                              child: IconButton.filled(
                                visualDensity: VisualDensity.compact,
                                iconSize: 16,
                                onPressed: () =>
                                    setState(() => _photos.removeAt(i)),
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ),
                          ],
                        ),
                      if (_photos.length < _maxPhotos) ...[
                        _AddTile(
                          key: const ValueKey('note-camera'),
                          icon: Icons.photo_camera_rounded,
                          label: tr(context, 'صوّر', 'Camera'),
                          onTap: () => _addPhotos(true),
                        ),
                        _AddTile(
                          key: const ValueKey('note-gallery'),
                          icon: Icons.photo_library_rounded,
                          label: tr(context, 'من الصور', 'Gallery'),
                          onTap: () => _addPhotos(false),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    key: const ValueKey('note-file'),
                    onPressed: _addDocument,
                    icon: const Icon(Icons.picture_as_pdf_rounded),
                    label: Text(
                      _document?.name ??
                          tr(
                            context,
                            'ولا اختار ملف PDF / Word',
                            'Or pick a PDF / Word file',
                          ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const ValueKey('note-text'),
                    controller: _text,
                    minLines: 3,
                    maxLines: 8,
                    maxLength: 30000,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: tr(
                        context,
                        'ولا الصق نص الدرس هنا…',
                        'Or paste the lesson text here…',
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const ValueKey('note-go'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                      backgroundColor: ChatFlexColors.orange,
                    ),
                    onPressed: _summarize,
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: Text(tr(context, 'لخّص', 'Summarize')),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      context,
                      'نصيحة: صوّر الصفحة كاملة في ضو باهي. الملخص يحسب رسالة وحدة.',
                      'Tip: shoot each full page in good light. Counts as one message.',
                    ),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({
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

/// One summary: the lesson in short, key points, terms, flash cards and an
/// exam tip. «امتحني فيه» writes an exam from it.
class NoteScreen extends StatefulWidget {
  const NoteScreen({
    super.key,
    required this.api,
    required this.noteId,
    required this.onExplain,
    this.initial,
    this.grade,
    this.onSubscribe,
  });

  final ChatFlexApiClient api;
  final int noteId;
  final Map<String, dynamic>? initial;
  final String? grade;
  final VoidCallback? onSubscribe;
  final void Function(StudyChatRequest request) onExplain;

  @override
  State<NoteScreen> createState() => _NoteScreenState();
}

class _NoteScreenState extends State<NoteScreen> {
  late Map<String, dynamic>? _note = widget.initial;
  Object? _error;

  @override
  void initState() {
    super.initState();
    if (_note == null) _load();
  }

  Future<void> _load() async {
    try {
      final note = await widget.api.studyNote(widget.noteId);
      if (mounted) setState(() => _note = note);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _delete() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, 'نمسح الملخص؟', 'Delete this summary?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr(context, 'لا', 'No')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr(context, 'امسح', 'Delete')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    try {
      await widget.api.studyDeleteNote(widget.noteId);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(studyError(context, e))));
      }
    }
  }

  void _quiz() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuizFlow(
          api: widget.api,
          subject: _note!['subject'] as String,
          grade: widget.grade,
          noteId: widget.noteId,
          onSubscribe: widget.onSubscribe,
          onExplain: widget.onExplain,
        ),
      ),
    );
  }

  void _ask() {
    final subject = StudySubject.of(_note!['subject'] as String?);
    widget.onExplain(
      StudyChatRequest(
        subject: subject.id,
        subjectName: subject.name(context),
        grade: widget.grade,
        prompt: tr(
          context,
          'عندي ملخص درس «${_note!['title']}»:\n${_note!['summary']}\nاشرحلي الدرس هذا ببساطة مع مثال محلول.',
          'Here is my summary of «${_note!['title']}»:\n${_note!['summary']}\nExplain this lesson simply with a solved example.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final note = _note;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          note?['title'] as String? ?? tr(context, 'الملخص', 'Summary'),
        ),
        actions: [
          if (note != null)
            IconButton(
              tooltip: tr(context, 'امسح', 'Delete'),
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: note == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Text(studyError(context, _error!)),
            )
          : _body(context, note),
      bottomNavigationBar: note == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('note-ask'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                        ),
                        onPressed: _ask,
                        icon: const Icon(Icons.chat_bubble_outline_rounded),
                        label: Text(tr(context, 'اشرحلي الدرس', 'Explain it')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('note-quiz'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          backgroundColor: ChatFlexColors.orange,
                        ),
                        onPressed: _quiz,
                        icon: const Icon(Icons.quiz_rounded),
                        label: Text(tr(context, 'امتحني فيه', 'Quiz me')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _body(BuildContext context, Map<String, dynamic> note) {
    final subject = StudySubject.of(note['subject'] as String?);
    final points = ((note['points'] as List?) ?? const []).cast<String>();
    final terms = ((note['terms'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final cards = ((note['cards'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final tip = note['tip'] as String? ?? '';
    Widget section(IconData icon, String title, Widget child) => Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: subject.color, size: 20),
              const SizedBox(width: 8),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
    return ListView(
      key: const ValueKey('note-body'),
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
      children: [
        Chip(
          avatar: Icon(subject.icon, color: subject.color, size: 18),
          label: Text(subject.name(context)),
        ),
        if ((note['summary'] as String? ?? '').isNotEmpty)
          section(
            Icons.subject_rounded,
            tr(context, 'الملخص', 'Summary'),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: SelectableText(
                  note['summary'] as String,
                  style: const TextStyle(fontSize: 16, height: 1.6),
                ),
              ),
            ),
          ),
        if (points.isNotEmpty)
          section(
            Icons.checklist_rounded,
            tr(context, 'أهم النقاط', 'Key points'),
            Column(
              children: [
                for (final p in points)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 7),
                          child: Icon(
                            Icons.circle,
                            size: 8,
                            color: subject.color,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(p, style: const TextStyle(height: 1.5)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (terms.isNotEmpty)
          section(
            Icons.translate_rounded,
            tr(context, 'المصطلحات والقوانين', 'Terms and laws'),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final t in terms)
                    ListTile(
                      dense: true,
                      title: Text(
                        t['term'] as String? ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(t['meaning'] as String? ?? ''),
                    ),
                ],
              ),
            ),
          ),
        if (cards.isNotEmpty)
          section(
            Icons.style_rounded,
            tr(
              context,
              'بطاقات المراجعة (اضغط تقلب)',
              'Flash cards (tap to flip)',
            ),
            SizedBox(
              height: 190,
              child: PageView.builder(
                controller: PageController(viewportFraction: .88),
                itemCount: cards.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: _FlashCard(
                    key: ValueKey('card-$i'),
                    question: cards[i]['q'] as String? ?? '',
                    answer: cards[i]['a'] as String? ?? '',
                    color: subject.color,
                    label: '${i + 1}/${cards.length}',
                  ),
                ),
              ),
            ),
          ),
        if (tip.isNotEmpty)
          section(
            Icons.lightbulb_rounded,
            tr(context, 'نصيحة للامتحان', 'Exam tip'),
            Card(
              margin: EdgeInsets.zero,
              color: ChatFlexColors.amber.withValues(alpha: .18),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(tip, style: const TextStyle(height: 1.5)),
              ),
            ),
          ),
      ],
    );
  }
}

class _FlashCard extends StatefulWidget {
  const _FlashCard({
    super.key,
    required this.question,
    required this.answer,
    required this.color,
    required this.label,
  });

  final String question;
  final String answer;
  final Color color;
  final String label;

  @override
  State<_FlashCard> createState() => _FlashCardState();
}

class _FlashCardState extends State<_FlashCard> {
  bool _flipped = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() => _flipped = !_flipped),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _flipped ? 1 : 0),
        duration: const Duration(milliseconds: 380),
        builder: (context, v, _) {
          final back = v > .5;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, .001)
              ..rotateY(v * math.pi),
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()..rotateY(back ? math.pi : 0),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: back
                      ? widget.color
                      : widget.color.withValues(alpha: .12),
                ),
                child: Column(
                  children: [
                    Align(
                      alignment: AlignmentDirectional.topEnd,
                      child: Text(
                        back ? tr(context, 'الجواب', 'Answer') : widget.label,
                        style: TextStyle(
                          color: back ? Colors.white70 : widget.color,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          back ? widget.answer : widget.question,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            height: 1.5,
                            color: back ? Colors.white : null,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
