import 'dart:async';
import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:design_system/design_system.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'note_screen.dart';
import 'study_common.dart';

/// «لخّصلي المحاضرة»: record the lecture (or pick a recording) and get a
/// summary, key points, terms and review cards, like a ملزمة.
class LectureScreen extends StatefulWidget {
  const LectureScreen({
    super.key,
    required this.api,
    required this.subject,
    required this.onExplain,
    this.onSubscribe,
  });

  final ChatFlexApiClient api;
  final String subject;
  final VoidCallback? onSubscribe;
  final void Function(StudyChatRequest request) onExplain;

  @override
  State<LectureScreen> createState() => _LectureScreenState();
}

class _LectureScreenState extends State<LectureScreen> {
  /// About 100 minutes of speech at 32 kbps stays under the server's 25 MB.
  static const _maxBytes = 25 * 1024 * 1024;
  static const _maxRecording = Duration(minutes: 100);

  final _recorder = AudioRecorder();
  late String _subject = widget.subject == 'research'
      ? 'general'
      : widget.subject;
  Timer? _tick;
  Duration _elapsed = Duration.zero;
  bool _recording = false;
  bool _working = false;
  ({Uint8List bytes, String name, int seconds})? _audio;

  @override
  void dispose() {
    _tick?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _record() async {
    if (_recording) return _stop();
    if (!await _recorder.hasPermission()) {
      if (mounted) {
        _snack(
          tr(
            context,
            'لازم تسمح للتطبيق بالمايك من الإعدادات.',
            'Allow the microphone in Settings.',
          ),
        );
      }
      return;
    }
    final dir = await getTemporaryDirectory();
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 32000,
        sampleRate: 16000,
        numChannels: 1,
      ),
      path: '${dir.path}/lecture-${DateTime.now().millisecondsSinceEpoch}.m4a',
    );
    setState(() {
      _recording = true;
      _audio = null;
      _elapsed = Duration.zero;
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsed += const Duration(seconds: 1));
      if (_elapsed >= _maxRecording) _stop();
    });
  }

  Future<void> _stop() async {
    _tick?.cancel();
    final path = await _recorder.stop();
    final seconds = _elapsed.inSeconds;
    if (!mounted) return;
    setState(() => _recording = false);
    if (path == null || seconds < 10) return;
    final bytes = await XFile(path).readAsBytes();
    if (mounted) {
      setState(
        () => _audio = (bytes: bytes, name: 'lecture.m4a', seconds: seconds),
      );
    }
  }

  Future<void> _pick() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.audio);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxBytes) {
        if (mounted) {
          _snack(
            tr(
              context,
              'الملف أكبر من 25 ميجا. سجّل بالتطبيق ولا قصّه.',
              'File is over 25 MB.',
            ),
          );
        }
        return;
      }
      final seconds = await _duration(file.path, bytes.length);
      if (mounted) {
        setState(
          () => _audio = (bytes: bytes, name: file.name, seconds: seconds),
        );
      }
    } catch (_) {}
  }

  /// The recording's length from the player, or a guess from its size.
  Future<int> _duration(String? path, int length) async {
    if (path != null) {
      final player = AudioPlayer();
      try {
        await player.setSource(DeviceFileSource(path));
        final d = await player.getDuration();
        if (d != null && d.inSeconds >= 10) return d.inSeconds;
      } catch (_) {
      } finally {
        await player.dispose();
      }
    }
    return (length / 4000).ceil().clamp(10, 10800);
  }

  Future<void> _summarize() async {
    final audio = _audio;
    if (audio == null) return;
    StudyPrefs.save(subject: _subject);
    setState(() => _working = true);
    try {
      final note = await widget.api.studyCreateLecture(
        subject: _subject,
        audio: audio.bytes,
        fileName: audio.name,
        seconds: audio.seconds,
      );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => NoteScreen(
            api: widget.api,
            noteId: note['id'] as int,
            initial: note,
            grade: 'uni',
            onSubscribe: widget.onSubscribe,
            onExplain: widget.onExplain,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _working = false);
      _snack(studyError(context, e));
    }
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  String _clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final audio = _audio;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'لخّصلي المحاضرة', 'Summarize a lecture')),
      ),
      body: _working
          ? StudyWorking(
              hints: [
                tr(context, 'نسمعوا المحاضرة…', 'Listening to the lecture…'),
                tr(context, 'نكتبوا كلام الدكتور…', 'Writing it down…'),
                tr(
                  context,
                  'نطلعوا النقاط المهمة والبطاقات…',
                  'Pulling out points and cards…',
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  tr(
                    context,
                    'حط التلفون قريب من الدكتور وسجّل المحاضرة، ولا اختار تسجيل عندك. نطلعولك ملخص ونقاط ومصطلحات وبطاقات مراجعة.',
                    'Record the lecture or pick a recording. You get a summary, points, terms and cards.',
                  ),
                ),
                const SizedBox(height: 16),
                SubjectChips(
                  selected: _subject,
                  onPick: (s) => setState(() => _subject = s),
                ),
                const SizedBox(height: 28),
                Center(
                  child: GestureDetector(
                    key: const ValueKey('lecture-record'),
                    onTap: _record,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _recording
                            ? const Color(0xFFE11D48)
                            : ChatFlexColors.orange,
                        boxShadow: [
                          BoxShadow(
                            color:
                                (_recording
                                        ? const Color(0xFFE11D48)
                                        : ChatFlexColors.orange)
                                    .withValues(alpha: .35),
                            blurRadius: _recording ? 28 : 12,
                            spreadRadius: _recording ? 6 : 0,
                          ),
                        ],
                      ),
                      child: Icon(
                        _recording ? Icons.stop_rounded : Icons.mic_rounded,
                        color: Colors.white,
                        size: 54,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Text(
                    _recording
                        ? _clock(_elapsed)
                        : tr(context, 'اضغط باش تسجّل', 'Tap to record'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 16),
                Center(
                  child: TextButton.icon(
                    key: const ValueKey('lecture-pick'),
                    onPressed: _recording ? null : _pick,
                    icon: const Icon(Icons.audio_file_outlined),
                    label: Text(
                      tr(context, 'اختار تسجيل من التلفون', 'Pick a recording'),
                    ),
                  ),
                ),
                if (audio != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.graphic_eq_rounded,
                        color: ChatFlexColors.orange,
                      ),
                      title: Text(audio.name),
                      subtitle: Text(_clock(Duration(seconds: audio.seconds))),
                      trailing: IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => _audio = null),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    key: const ValueKey('lecture-go'),
                    onPressed: _summarize,
                    icon: const Icon(Icons.auto_awesome),
                    label: Text(
                      tr(
                        context,
                        'لخّصها (${(audio.seconds / 60 / 15).ceil().clamp(1, 99)} رسالة)',
                        'Summarize (${(audio.seconds / 60 / 15).ceil().clamp(1, 99)} messages)',
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr(
                      context,
                      'كل ربع ساعة من المحاضرة برسالة. الحساب المجاني لين 15 دقيقة.',
                      'One message per 15 minutes. Free accounts up to 15 minutes.',
                    ),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
    );
  }
}
