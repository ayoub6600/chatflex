import 'dart:math';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../study/study_common.dart';

/// What the dictation bar is doing.
enum DictationStage {
  /// Hearing the customer.
  listening,

  /// ✓ tapped: the last phrase is still being written.
  finishing,

  /// The final fixing pass.
  polishing,
}

/// The message box's text during and after voice typing: the phrase still
/// being spoken is grey (an early guess), and words the fixing pass doubts get
/// an orange wavy line so they are easy to spot and fix.
class DictationTextController extends TextEditingController {
  /// From here to the end the text is an early guess.
  int? guessFrom;

  /// Words to mark as doubtful.
  List<String> unsure = const [];

  void clearMarks() {
    if (guessFrom == null && unsure.isEmpty) return;
    guessFrom = null;
    unsure = const [];
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final from = guessFrom;
    final marks = <(int, int)>[];
    for (final word in unsure) {
      if (word.isEmpty) continue;
      var at = text.indexOf(word);
      while (at >= 0) {
        marks.add((at, at + word.length));
        at = text.indexOf(word, at + word.length);
      }
    }
    final composing = withComposing && value.isComposingRangeValid;
    if ((from == null || from >= text.length) && marks.isEmpty || composing) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    marks.sort((a, b) => a.$1.compareTo(b.$1));
    final guess = (style ?? const TextStyle()).copyWith(
      color: (style?.color ?? Theme.of(context).colorScheme.onSurface)
          .withValues(alpha: .45),
    );
    final doubt = (style ?? const TextStyle()).copyWith(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.wavy,
      decorationColor: ChatFlexColors.orangeStrong,
      decorationThickness: 1.6,
    );
    final spans = <TextSpan>[];
    var cursor = 0;
    void plain(int end) {
      if (end <= cursor) return;
      final guessStart = from == null ? end : from.clamp(cursor, end);
      if (guessStart > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, guessStart)));
      }
      if (end > guessStart) {
        spans.add(
          TextSpan(text: text.substring(guessStart, end), style: guess),
        );
      }
      cursor = end;
    }

    for (final (start, end) in marks) {
      if (start < cursor) continue;
      plain(start);
      spans.add(TextSpan(text: text.substring(start, end), style: doubt));
      cursor = end;
    }
    plain(text.length);
    return TextSpan(style: style, children: spans);
  }
}

/// Shown in place of the composer's buttons while the customer talks:
/// cancel, a live heartbeat line that follows the voice, a timer against the
/// limit, and a big done button that pulses with the voice. Under it a line
/// says what is happening and teaches the spoken commands.
class DictationBar extends StatefulWidget {
  const DictationBar({
    super.key,
    required this.level,
    required this.onCancel,
    required this.onDone,
    this.stage = DictationStage.listening,
    this.limit = const Duration(minutes: 5),
    this.strong = false,
    this.cancelTooltip,
    this.doneTooltip,
  });

  /// Mic loudness, 0 to 1.
  final double level;
  final VoidCallback onCancel;
  final VoidCallback onDone;
  final DictationStage stage;
  final Duration limit;

  /// The strong engine is writing (not the phone's own recognizer).
  final bool strong;
  final String? cancelTooltip;
  final String? doneTooltip;

  @override
  State<DictationBar> createState() => _DictationBarState();
}

class _DictationBarState extends State<DictationBar>
    with SingleTickerProviderStateMixin {
  static const _samples = 56;
  static const _step = Duration(milliseconds: 45);

  late final Ticker _ticker;
  final _wave = List<double>.filled(_samples, 0, growable: true);
  Duration _elapsed = Duration.zero;
  Duration _lastSample = Duration.zero;
  double _smooth = 0;
  double _shift = 0;
  int _beat = 0;
  final _random = Random();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration elapsed) {
    final listening = widget.stage == DictationStage.listening;
    // Follow the voice quickly when it rises, ease down when it falls.
    final target = listening ? widget.level.clamp(0.0, 1.0) : 0.0;
    _smooth += (target - _smooth) * (target > _smooth ? .45 : .12);
    while (elapsed - _lastSample >= _step) {
      _lastSample += _step;
      _beat++;
      // A faint breath so the line looks alive in silence.
      final idle = .05 + .03 * sin(_beat / 3);
      final jitter = .75 + _random.nextDouble() * .5;
      final amp = max(idle, pow(_smooth, .7) * jitter);
      _wave
        ..removeAt(0)
        ..add(amp.toDouble());
    }
    setState(() {
      if (listening) _elapsed = elapsed;
      _shift = (elapsed - _lastSample).inMicroseconds / _step.inMicroseconds;
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  String _clock(Duration time) {
    final seconds = time.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  String _caption(BuildContext context) {
    switch (widget.stage) {
      case DictationStage.finishing:
        return tr(context, 'نكمّل نكتب آخر كلام…', 'Writing your last words…');
      case DictationStage.polishing:
        return tr(context, 'نراجع الكلام ونصلّحه…', 'Checking the words…');
      case DictationStage.listening:
        final hints = [
          tr(context, 'نسمع فيك… احكي على راحتك', 'Listening… take your time'),
          tr(
            context,
            'قول «نقطة» ولا «فاصلة» ولا «علامة استفهام»',
            'Say “period”, “comma” or “question mark”',
          ),
          tr(
            context,
            'قول «سطر جديد» ولا «امسح آخر كلمة»',
            'Say “new line” to break the line',
          ),
        ];
        final hint = hints[(_elapsed.inSeconds ~/ 4) % hints.length];
        return widget.strong
            ? '${tr(context, 'دقة عالية', 'High accuracy')} · $hint'
            : hint;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final listening = widget.stage == DictationStage.listening;
    final left = widget.limit - _elapsed;
    final ending = listening && left <= const Duration(seconds: 30);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            textDirection: TextDirection.ltr,
            children: [
              IconButton(
                key: const ValueKey('dictation-cancel'),
                tooltip: widget.cancelTooltip,
                onPressed: widget.onCancel,
                icon: const Icon(Icons.close_rounded),
              ),
              Expanded(
                child: SizedBox(
                  key: const ValueKey('listening-wave'),
                  height: 40,
                  child: listening
                      ? CustomPaint(
                          painter: _HeartbeatPainter(
                            wave: _wave,
                            shift: _shift,
                            color: ChatFlexColors.orange,
                            accent: ChatFlexColors.orangeStrong,
                            baseline: scheme.onSurface.withValues(alpha: .10),
                          ),
                        )
                      : Center(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              key: const ValueKey('dictation-working'),
                              minHeight: 4,
                              color: ChatFlexColors.orangeStrong,
                              backgroundColor: ChatFlexColors.orange.withValues(
                                alpha: .15,
                              ),
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 250),
                style: TextStyle(
                  color: ending ? Colors.redAccent : scheme.onSurfaceVariant,
                  fontSize: 13,
                  fontWeight: ending ? FontWeight.w700 : FontWeight.w400,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  fontFamily: 'Roboto',
                ),
                child: Text(
                  ending
                      ? _clock(left.isNegative ? Duration.zero : left)
                      : _clock(_elapsed),
                  key: const ValueKey('dictation-clock'),
                ),
              ),
              const SizedBox(width: 8),
              _DoneButton(
                level: listening ? _smooth : 0,
                tooltip: widget.doneTooltip,
                onPressed: listening ? widget.onDone : null,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Row(
                key: ValueKey(_caption(context)),
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.strong || !listening) ...[
                    const Icon(
                      Icons.auto_awesome_rounded,
                      size: 14,
                      color: ChatFlexColors.orangeStrong,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      _caption(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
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

/// The ✓: big enough for a thumb, with a soft ring that breathes with the voice.
class _DoneButton extends StatelessWidget {
  const _DoneButton({
    required this.level,
    required this.onPressed,
    this.tooltip,
  });

  final double level;
  final VoidCallback? onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final ring = 6 + level * 10;
    return SizedBox(
      width: 64,
      height: 64,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            width: 48 + ring,
            height: 48 + ring,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: ChatFlexColors.orange.withValues(
                alpha: onPressed == null ? 0 : .12 + level * .18,
              ),
            ),
          ),
          SizedBox(
            width: 48,
            height: 48,
            child: IconButton.filled(
              key: const ValueKey('dictation-done'),
              tooltip: tooltip,
              onPressed: onPressed,
              style: IconButton.styleFrom(
                backgroundColor: ChatFlexColors.orangeStrong,
                foregroundColor: Colors.white,
                disabledBackgroundColor: ChatFlexColors.orangeStrong.withValues(
                  alpha: .5,
                ),
                disabledForegroundColor: Colors.white,
              ),
              icon: onPressed == null
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_rounded, size: 26),
            ),
          ),
        ],
      ),
    );
  }
}

/// After dictation: the doubtful words as chips (tap to fix it in one go)
/// and «أعد» to say it again.
class DictationReviewRow extends StatelessWidget {
  const DictationReviewRow({
    super.key,
    required this.unsure,
    required this.onFix,
    required this.onRedo,
  });

  final List<String> unsure;
  final void Function(String word) onFix;
  final VoidCallback onRedo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ActionChip(
              key: const ValueKey('dictation-redo'),
              avatar: const Icon(Icons.replay_rounded, size: 16),
              label: Text(tr(context, 'أعد', 'Say again')),
              visualDensity: VisualDensity.compact,
              onPressed: onRedo,
            ),
            for (final word in unsure) ...[
              const SizedBox(width: 6),
              ActionChip(
                key: ValueKey('dictation-fix-$word'),
                avatar: const Icon(
                  Icons.edit_rounded,
                  size: 15,
                  color: ChatFlexColors.orangeStrong,
                ),
                label: Text(
                  word,
                  style: const TextStyle(
                    decoration: TextDecoration.underline,
                    decorationStyle: TextDecorationStyle.wavy,
                    decorationColor: ChatFlexColors.orangeStrong,
                  ),
                ),
                tooltip: tr(context, 'صلّح الكلمة', 'Fix this word'),
                visualDensity: VisualDensity.compact,
                onPressed: () => onFix(word),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One doubtful word, fixed in one go.
Future<String?> askDictationFix(BuildContext context, String word) =>
    showDialog<String>(
      context: context,
      builder: (_) => _FixWordDialog(word: word),
    );

class _FixWordDialog extends StatefulWidget {
  const _FixWordDialog({required this.word});

  final String word;

  @override
  State<_FixWordDialog> createState() => _FixWordDialogState();
}

class _FixWordDialogState extends State<_FixWordDialog> {
  late final _field = TextEditingController(
    text: widget.word,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.word.length);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr(context, 'صلّح الكلمة', 'Fix the word')),
      content: TextField(
        key: const ValueKey('dictation-fix-field'),
        controller: _field,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (value) => Navigator.pop(context, value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr(context, 'إلغاء', 'Cancel')),
        ),
        FilledButton(
          key: const ValueKey('dictation-fix-save'),
          onPressed: () => Navigator.pop(context, _field.text.trim()),
          child: Text(tr(context, 'تمام', 'Done')),
        ),
      ],
    );
  }
}

/// A scrolling ECG-style line: each sample is one up/down swing whose height
/// is the voice level, smoothed into a continuous curve with a soft glow.
class _HeartbeatPainter extends CustomPainter {
  _HeartbeatPainter({
    required this.wave,
    required this.shift,
    required this.color,
    required this.accent,
    required this.baseline,
  });

  final List<double> wave;
  final double shift;
  final Color color;
  final Color accent;
  final Color baseline;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawLine(
      Offset(0, mid),
      Offset(size.width, mid),
      Paint()
        ..color = baseline
        ..strokeWidth = 1,
    );
    final gap = size.width / (wave.length - 2);
    final points = <Offset>[];
    for (var i = 0; i < wave.length; i++) {
      final x = (i - shift) * gap;
      final sign = i.isEven ? -1 : 1;
      points.add(Offset(x, mid + sign * wave[i] * (mid - 2)));
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      final c = (a.dx + b.dx) / 2;
      path.cubicTo(c, a.dy, c, b.dy, b.dx, b.dy);
    }
    // Fade at both ends so the line flows in and out of the bar.
    final shader = LinearGradient(
      colors: [
        color.withValues(alpha: 0),
        color,
        accent,
        accent.withValues(alpha: 0),
      ],
      stops: const [0, .18, .82, 1],
    ).createShader(Offset.zero & size);
    canvas.drawPath(
      path,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = color.withValues(alpha: .35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_HeartbeatPainter old) => true;
}
