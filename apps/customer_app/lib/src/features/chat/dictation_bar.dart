import 'dart:math';
import 'dart:ui';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Shown in place of the composer's buttons while the customer talks:
/// cancel, a live heartbeat line that follows the voice, a timer, and done.
/// The words themselves land in the message box above as they are heard.
class DictationBar extends StatefulWidget {
  const DictationBar({
    super.key,
    required this.level,
    required this.onCancel,
    required this.onDone,
    this.cancelTooltip,
    this.doneTooltip,
  });

  /// Mic loudness, 0 to 1.
  final double level;
  final VoidCallback onCancel;
  final VoidCallback onDone;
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
    // Follow the voice quickly when it rises, ease down when it falls.
    final target = widget.level.clamp(0.0, 1.0);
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
      _elapsed = elapsed;
      _shift = (elapsed - _lastSample).inMicroseconds / _step.inMicroseconds;
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final seconds = _elapsed.inSeconds;
    final clock =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
      child: Row(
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
              child: CustomPaint(
                painter: _HeartbeatPainter(
                  wave: _wave,
                  shift: _shift,
                  color: ChatFlexColors.orange,
                  accent: ChatFlexColors.orangeStrong,
                  baseline: scheme.onSurface.withValues(alpha: .10),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            clock,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 13,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            key: const ValueKey('dictation-done'),
            tooltip: widget.doneTooltip,
            onPressed: widget.onDone,
            style: IconButton.styleFrom(
              backgroundColor: ChatFlexColors.orangeStrong,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.check_rounded),
          ),
        ],
      ),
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
