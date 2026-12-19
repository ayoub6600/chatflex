import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// The balance as a living orb instead of numbers: a round glass filled with
/// liquid to what is left of the plans, with a moving wave and rising bubbles.
/// Green when full, orange in the middle, red when nearly empty. When a
/// message is spent the level slides down. No plan: an empty glass with «+».
class BalanceOrb extends StatefulWidget {
  const BalanceOrb({
    super.key,
    required this.left,
    required this.total,
    this.size = 34,
  });

  /// Messages left, or null without a plan.
  final int? left;
  final int total;
  final double size;

  /// How full the orb is, 0 to 1.
  static double fill(int? left, int total) {
    if (left == null || left <= 0) return 0;
    if (total <= 0) return 1;
    return (left / total).clamp(.04, 1.0);
  }

  /// Green when full, amber in the middle, red when nearly empty (by hue,
  /// so the middle stays a clean amber, not olive).
  static Color colorFor(double fill) {
    const red = HSVColor.fromAHSV(1, 358, .72, .9);
    const amber = HSVColor.fromAHSV(1, 38, .9, 1);
    const green = HSVColor.fromAHSV(1, 152, .72, .78);
    final f = fill.clamp(0.0, 1.0);
    return (f < .5
            ? HSVColor.lerp(red, amber, f * 2)!
            : HSVColor.lerp(amber, green, (f - .5) * 2)!)
        .toColor();
  }

  @override
  State<BalanceOrb> createState() => _BalanceOrbState();
}

class _BalanceOrbState extends State<BalanceOrb>
    with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );

  @override
  void initState() {
    super.initState();
    if (OctopusCharacter.animate) _wave.repeat();
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fill = BalanceOrb.fill(widget.left, widget.total);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: fill),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, level, _) => AnimatedBuilder(
        animation: _wave,
        builder: (context, _) => CustomPaint(
          size: Size.square(widget.size),
          painter: _OrbPainter(
            level: level,
            phase: reduced ? 0 : _wave.value,
            color: BalanceOrb.colorFor(level),
            empty: widget.left == null,
            outline: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  _OrbPainter({
    required this.level,
    required this.phase,
    required this.color,
    required this.empty,
    required this.outline,
  });

  final double level;
  final double phase;
  final Color color;
  final bool empty;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final c = Offset(r, r);
    final circle = Path()..addOval(Rect.fromCircle(center: c, radius: r - 1.5));
    canvas.drawCircle(
      c,
      r - 1.5,
      Paint()..color = color.withValues(alpha: empty ? .05 : .12),
    );
    if (empty) {
      final plus = Paint()
        ..color = outline
        ..strokeWidth = size.width * .08
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(c - Offset(r * .35, 0), c + Offset(r * .35, 0), plus);
      canvas.drawLine(c - Offset(0, r * .35), c + Offset(0, r * .35), plus);
    } else if (level > 0) {
      canvas.save();
      canvas.clipPath(circle);
      final a = phase * 2 * math.pi;
      final surface = size.height * (1 - level);
      final amp = size.height * .045;
      Path wave(double shift, double k) {
        final path = Path()..moveTo(0, size.height);
        for (var x = 0.0; x <= size.width; x += 1) {
          path.lineTo(
            x,
            surface +
                amp * math.sin(x / size.width * 2 * math.pi * k + a + shift),
          );
        }
        return path
          ..lineTo(size.width, size.height)
          ..close();
      }

      canvas.drawPath(
        wave(1.6, 1.3),
        Paint()..color = color.withValues(alpha: .45),
      );
      canvas.drawPath(
        wave(0, 1),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: .95),
              Color.lerp(color, Colors.black, .25)!,
            ],
          ).createShader(Offset.zero & size),
      );
      // Bubbles rise through the liquid.
      final bubble = Paint()..color = Colors.white.withValues(alpha: .55);
      for (var i = 0; i < 4; i++) {
        final p = (phase + i * .27) % 1;
        final y = size.height - p * (size.height - surface);
        final x = size.width * (.25 + .17 * i) + math.sin(a * 2 + i) * 1.5;
        if (y > surface + 2) {
          canvas.drawCircle(
            Offset(x, y),
            size.width * (.025 + .01 * (i % 2)),
            bubble,
          );
        }
      }
      canvas.restore();
    }
    // Glass rim and shine.
    canvas.drawCircle(
      c,
      r - 1.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = empty ? outline : color.withValues(alpha: .9),
    );
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * .7),
      math.pi * 1.1,
      math.pi * .45,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * .07
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: .5),
    );
  }

  @override
  bool shouldRepaint(_OrbPainter old) =>
      old.level != level ||
      old.phase != phase ||
      old.color != color ||
      old.empty != empty;
}
