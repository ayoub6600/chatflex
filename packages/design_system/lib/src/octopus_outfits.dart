import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'chatflex_theme.dart';
import 'octopus_look.dart';

/// Draws what the customer dressed their octopus in, in the same 1024-unit
/// space as the character (head dome x 290..734, y 190..640, eyes at y 455).
///
/// Called in three layers so things sit right: [behind] the head (hood, ears,
/// antennas), [onHead] under the face (ninja band, robot panels) and [front]
/// over the face (whiskers, clothes, glasses, hat).
class OctopusOutfits {
  const OctopusOutfits._();

  static const _cocoa = ChatFlexColors.cocoa;
  static const _ivory = ChatFlexColors.warmIvory;

  /// The head outline, for clipping clothes to its edge.
  static Path head() => Path()
    ..moveTo(290, 540)
    ..cubicTo(280, 340, 380, 190, 512, 190)
    ..cubicTo(644, 190, 744, 340, 734, 540)
    ..quadraticBezierTo(730, 640, 640, 640)
    ..lineTo(384, 640)
    ..quadraticBezierTo(294, 640, 290, 540)
    ..close();

  static Paint _fill(Color color) => Paint()..color = color;
  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static void behind(Canvas canvas, OctopusLook look, double t) {
    final skin = look.colors;
    if (look.outfit == 'hoodie') {
      final hood = Path()
        ..moveTo(262, 600)
        ..cubicTo(236, 330, 360, 150, 512, 150)
        ..cubicTo(664, 150, 788, 330, 762, 600)
        ..quadraticBezierTo(752, 668, 640, 668)
        ..lineTo(384, 668)
        ..quadraticBezierTo(272, 668, 262, 600)
        ..close();
      canvas.drawPath(hood, _fill(const Color(0xFF3F4A5C)));
      canvas.drawPath(hood, _stroke(const Color(0xFF2B3340), 8));
    }
    if (!look.isOctopus) return;
    switch (look.style) {
      case 'kitten':
        for (final side in [-1.0, 1.0]) {
          final x = 512 + side * 150;
          final ear = Path()
            ..moveTo(x - side * 70, 262)
            ..lineTo(x + side * 34, 140 + math.sin(t * 2 + side) * 4)
            ..lineTo(x + side * 80, 300)
            ..close();
          canvas.drawPath(ear, _fill(skin.middle));
          final inner = Path()
            ..moveTo(x - side * 34, 262)
            ..lineTo(x + side * 30, 178)
            ..lineTo(x + side * 56, 282)
            ..close();
          canvas.drawPath(inner, _fill(const Color(0xFFFFB3B3)));
        }
      case 'bunny':
        for (final side in [-1.0, 1.0]) {
          canvas.save();
          canvas.translate(512 + side * 88, 250);
          canvas.rotate(side * (.22 + .05 * math.sin(t * 1.6 + side)));
          final ear = RRect.fromRectAndRadius(
            const Rect.fromLTWH(-40, -210, 80, 240),
            const Radius.circular(40),
          );
          canvas.drawRRect(ear, _fill(skin.middle));
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(-20, -180, 40, 180),
              const Radius.circular(20),
            ),
            _fill(const Color(0xFFFFC7D6)),
          );
          canvas.restore();
        }
      case 'robot':
        canvas.drawLine(
          const Offset(512, 200),
          const Offset(512, 110),
          _stroke(const Color(0xFF8A96A8), 14),
        );
        final glow = .6 + .4 * math.sin(t * 4);
        canvas.drawCircle(
          const Offset(512, 100),
          30,
          Paint()
            ..color = const Color(0xFFFF4D4D).withValues(alpha: .35 * glow)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
        );
        canvas.drawCircle(
          const Offset(512, 100),
          20,
          _fill(const Color(0xFFFF4D4D)),
        );
      case 'alien':
        for (final side in [-1.0, 1.0]) {
          final sway = math.sin(t * 2.2 + side) * 12;
          final tip = Offset(512 + side * 120 + sway, 92);
          canvas.drawPath(
            Path()
              ..moveTo(512 + side * 70, 230)
              ..quadraticBezierTo(512 + side * 90, 150, tip.dx, tip.dy),
            _stroke(skin.shadow, 12),
          );
          canvas.drawCircle(tip, 24, _fill(const Color(0xFF7CFF6B)));
          canvas.drawCircle(
            tip + const Offset(-7, -7),
            7,
            _fill(_ivory.withValues(alpha: .8)),
          );
        }
    }
  }

  static void onHead(Canvas canvas, OctopusLook look, double t) {
    if (!look.isOctopus) return;
    switch (look.style) {
      case 'ninja':
        canvas.save();
        canvas.clipPath(head());
        canvas.drawRect(
          const Rect.fromLTRB(250, 392, 780, 520),
          _fill(const Color(0xFF26222B)),
        );
        canvas.restore();
        // The knot tails flutter on the side.
        final flutter = math.sin(t * 5) * 10;
        for (final dy in [-14.0, 14.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(728, 450)
              ..quadraticBezierTo(780, 440 + dy, 830, 470 + dy * 2 + flutter),
            _stroke(const Color(0xFF26222B), 22),
          );
        }
      case 'robot':
        final panel = _stroke(
          const Color(0xFF000000).withValues(alpha: .16),
          6,
        );
        canvas.drawPath(
          Path()
            ..moveTo(330, 330)
            ..quadraticBezierTo(512, 260, 694, 330),
          panel,
        );
        for (final x in [318.0, 706.0]) {
          canvas.drawCircle(Offset(x, 560), 14, _fill(const Color(0xFFB7C0CC)));
          canvas.drawLine(
            Offset(x - 7, 560),
            Offset(x + 7, 560),
            _stroke(const Color(0xFF6B7584), 4),
          );
        }
    }
  }

  static void front(Canvas canvas, OctopusLook look, double t) {
    if (look.isOctopus && look.style == 'kitten') {
      final whisker = _stroke(_cocoa.withValues(alpha: .55), 5);
      for (final side in [-1.0, 1.0]) {
        for (final dy in [-12.0, 8.0]) {
          canvas.drawLine(
            Offset(512 + side * 90, 560 + dy * .4),
            Offset(512 + side * 190, 548 + dy * 1.6),
            whisker,
          );
        }
      }
    }
    // Other characters wear their clothes on the body (see [outfit]).
    if (look.isOctopus) outfit(canvas, look, t);
    _glasses(canvas, look.glasses, t);
    if (!look.hatChoices.contains(look.hat)) return;
    // The haj keeps his red chechia unless another hat is picked.
    _hat(
      canvas,
      look.character == 'haj' && look.hat == 'none' ? 'chechia' : look.hat,
      t,
    );
  }

  /// The clothes. On the octopus they sit at the bottom of the head; other
  /// characters pass their [body] outline and how far down it starts.
  static void outfit(
    Canvas canvas,
    OctopusLook look,
    double t, {
    Path? body,
    double shift = 0,
  }) {
    if (look.outfit == 'none') return;
    canvas.save();
    canvas.translate(0, shift);
    _clothes(canvas, look, t, body?.shift(Offset(0, -shift)));
    canvas.restore();
  }

  static void _clothes(Canvas canvas, OctopusLook look, double t, Path? body) {
    Path head() => body ?? OctopusOutfits.head();
    switch (look.outfit) {
      case 'bowtie':
        _bow(canvas, const Offset(512, 642), const Color(0xFFE53935), 1);
      case 'suit':
        canvas.save();
        canvas.clipPath(head());
        canvas.drawRect(
          const Rect.fromLTRB(280, 598, 744, 650),
          _fill(const Color(0xFF2E3442)),
        );
        canvas.restore();
        for (final side in [-1.0, 1.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(512, 652)
              ..lineTo(512 + side * 70, 596)
              ..lineTo(512 + side * 26, 596)
              ..close(),
            _fill(_ivory),
          );
        }
        canvas.drawPath(
          Path()
            ..moveTo(498, 604)
            ..lineTo(526, 604)
            ..lineTo(534, 690)
            ..lineTo(512, 716)
            ..lineTo(490, 690)
            ..close(),
          _fill(const Color(0xFFC62828)),
        );
      case 'jersey':
        // A Libya fan scarf: red, black with the crescent and star, green.
        canvas.save();
        canvas.clipPath(head());
        canvas.drawRect(
          const Rect.fromLTRB(280, 584, 744, 602),
          _fill(const Color(0xFFE70013)),
        );
        canvas.drawRect(
          const Rect.fromLTRB(280, 602, 744, 626),
          _fill(const Color(0xFF111111)),
        );
        canvas.drawRect(
          const Rect.fromLTRB(280, 626, 744, 644),
          _fill(const Color(0xFF239E46)),
        );
        canvas.restore();
        canvas.drawCircle(const Offset(506, 614), 9, _fill(_ivory));
        canvas.drawCircle(
          const Offset(509, 614),
          7.5,
          _fill(const Color(0xFF111111)),
        );
        _star(canvas, const Offset(522, 614), 6, _fill(_ivory));
      case 'farmla':
        // The Libyan embroidered vest: deep red with gold trim.
        canvas.save();
        canvas.clipPath(head());
        canvas.drawRect(
          const Rect.fromLTRB(280, 590, 744, 650),
          _fill(const Color(0xFF8E1B2B)),
        );
        final gold = _stroke(const Color(0xFFE8B931), 6);
        canvas.drawLine(const Offset(280, 594), const Offset(744, 594), gold);
        for (var x = 330.0; x < 700; x += 46) {
          canvas.drawArc(
            Rect.fromCenter(center: Offset(x, 618), width: 30, height: 22),
            0,
            math.pi,
            false,
            gold,
          );
        }
        canvas.restore();
        for (final y in [606.0, 628.0]) {
          canvas.drawCircle(Offset(512, y), 6, _fill(const Color(0xFFE8B931)));
        }
      case 'scarf':
        canvas.save();
        canvas.clipPath(head());
        canvas.drawRect(
          const Rect.fromLTRB(280, 590, 744, 646),
          _fill(const Color(0xFF1E88E5)),
        );
        for (var x = 300.0; x < 744; x += 40) {
          canvas.drawLine(
            Offset(x, 590),
            Offset(x + 16, 646),
            _stroke(const Color(0xFF64B5F6), 8),
          );
        }
        canvas.restore();
        final swing = math.sin(t * 2) * 6;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(610 + swing, 620, 50, 120),
            const Radius.circular(12),
          ),
          _fill(const Color(0xFF1E88E5)),
        );
      case 'hoodie':
        for (final side in [-1.0, 1.0]) {
          final sway = math.sin(t * 2 + side) * 5;
          canvas.drawLine(
            Offset(512 + side * 60, 640),
            Offset(512 + side * 64 + sway, 720),
            _stroke(_ivory, 7),
          );
          canvas.drawCircle(
            Offset(512 + side * 64 + sway, 724),
            9,
            _fill(_ivory),
          );
        }
    }
  }

  static void _glasses(Canvas canvas, String glasses, double t) {
    const left = Offset(436, 455);
    const right = Offset(588, 455);
    switch (glasses) {
      case 'round':
        final frame = _stroke(const Color(0xFF3B2A20), 11);
        canvas.drawCircle(left, 68, frame);
        canvas.drawCircle(right, 68, frame);
        canvas.drawLine(const Offset(500, 448), const Offset(524, 448), frame);
        canvas.drawLine(const Offset(368, 448), const Offset(300, 430), frame);
        canvas.drawLine(const Offset(656, 448), const Offset(724, 430), frame);
      case 'sun':
        for (final c in [left, right]) {
          final lens = RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 142, height: 108),
            const Radius.circular(42),
          );
          canvas.drawRRect(lens, _fill(const Color(0xF0151A22)));
          canvas.drawRRect(lens, _stroke(const Color(0xFF0B0E13), 8));
          // A moving shine.
          final shine = (t * .4) % 1;
          canvas.save();
          canvas.clipRRect(lens);
          canvas.drawLine(
            Offset(c.dx - 90 + shine * 180, c.dy - 60),
            Offset(c.dx - 130 + shine * 180, c.dy + 60),
            _stroke(_ivory.withValues(alpha: .25), 16),
          );
          canvas.restore();
        }
        canvas.drawLine(
          const Offset(507, 440),
          const Offset(517, 440),
          _stroke(const Color(0xFF0B0E13), 10),
        );
      case 'star':
        for (final c in [left, right]) {
          _star(canvas, c, 84, _stroke(const Color(0xFFFFC21A), 10), inner: .5);
        }
      case 'heart':
        final beat = 1 + .05 * math.sin(t * 6);
        for (final c in [left, right]) {
          canvas.save();
          canvas.translate(c.dx, c.dy);
          canvas.scale(beat);
          final heart = _heart(64);
          canvas.drawPath(
            heart,
            _fill(const Color(0xFFFF3D7F).withValues(alpha: .55)),
          );
          canvas.drawPath(heart, _stroke(const Color(0xFFE0115F), 9));
          canvas.restore();
        }
    }
  }

  static void _hat(Canvas canvas, String hat, double t) {
    switch (hat) {
      case 'chechia':
        // The red Libyan chechia: short, round-topped felt cap.
        final cap = Path()
          ..moveTo(386, 262)
          ..cubicTo(392, 200, 420, 150, 512, 148)
          ..cubicTo(604, 150, 632, 200, 638, 262)
          ..quadraticBezierTo(512, 290, 386, 262)
          ..close();
        canvas.drawPath(
          cap,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFE53935), Color(0xFF9E1B1B)],
            ).createShader(const Rect.fromLTWH(386, 148, 252, 140)),
        );
        canvas.drawPath(
          Path()
            ..moveTo(392, 250)
            ..quadraticBezierTo(512, 278, 632, 250),
          _stroke(const Color(0xFF7A1212), 8),
        );
      case 'cap':
        final crown = Path()
          ..moveTo(352, 300)
          ..cubicTo(360, 190, 440, 150, 512, 150)
          ..cubicTo(600, 150, 668, 200, 676, 300)
          ..close();
        canvas.drawPath(crown, _fill(const Color(0xFF1565C0)));
        canvas.drawPath(
          Path()
            ..moveTo(600, 296)
            ..quadraticBezierTo(740, 280, 800, 318)
            ..quadraticBezierTo(720, 332, 600, 318)
            ..close(),
          _fill(const Color(0xFF0D47A1)),
        );
        canvas.drawCircle(const Offset(512, 156), 12, _fill(_ivory));
      case 'crown':
        final glint = .5 + .5 * math.sin(t * 3);
        final crown = Path()
          ..moveTo(400, 250)
          ..lineTo(392, 150)
          ..lineTo(452, 200)
          ..lineTo(512, 120)
          ..lineTo(572, 200)
          ..lineTo(632, 150)
          ..lineTo(624, 250)
          ..quadraticBezierTo(512, 270, 400, 250)
          ..close();
        canvas.drawPath(
          crown,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFE27A), Color(0xFFE0A100)],
            ).createShader(const Rect.fromLTWH(392, 120, 240, 150)),
        );
        for (final (x, c) in [
          (452.0, const Color(0xFFE53935)),
          (512.0, const Color(0xFF1E88E5)),
          (572.0, const Color(0xFF43A047)),
        ]) {
          canvas.drawCircle(Offset(x, 228), 13, _fill(c));
        }
        canvas.drawCircle(
          const Offset(512, 120),
          10 + 6 * glint,
          Paint()
            ..color = _ivory.withValues(alpha: .7 * glint)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      case 'headphones':
        canvas.drawPath(
          Path()
            ..moveTo(300, 430)
            ..cubicTo(290, 200, 400, 140, 512, 140)
            ..cubicTo(624, 140, 734, 200, 724, 430),
          _stroke(const Color(0xFF2B2F3A), 24),
        );
        for (final x in [292.0, 732.0]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(x, 460), width: 70, height: 120),
              const Radius.circular(30),
            ),
            _fill(const Color(0xFF2B2F3A)),
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(x, 460), width: 40, height: 84),
              const Radius.circular(20),
            ),
            _fill(ChatFlexColors.orange),
          );
        }
      case 'graduate':
        canvas.drawPath(
          Path()
            ..moveTo(420, 250)
            ..lineTo(420, 200)
            ..quadraticBezierTo(512, 220, 604, 200)
            ..lineTo(604, 250)
            ..quadraticBezierTo(512, 268, 420, 250)
            ..close(),
          _fill(const Color(0xFF1F2430)),
        );
        canvas.drawPath(
          Path()
            ..moveTo(512, 140)
            ..lineTo(690, 186)
            ..lineTo(512, 232)
            ..lineTo(334, 186)
            ..close(),
          _fill(const Color(0xFF2A303D)),
        );
        final swing = math.sin(t * 2.4) * 10;
        canvas.drawPath(
          Path()
            ..moveTo(512, 186)
            ..lineTo(660, 200)
            ..lineTo(664 + swing, 290),
          _stroke(const Color(0xFFFFC21A), 6),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(664 + swing, 300),
              width: 18,
              height: 30,
            ),
            const Radius.circular(6),
          ),
          _fill(const Color(0xFFFFC21A)),
        );
      case 'chef':
        final white = _fill(const Color(0xFFFFFFFF));
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(404, 200, 216, 70),
            const Radius.circular(14),
          ),
          white,
        );
        for (final (x, y, r) in [
          (430.0, 170.0, 54.0),
          (512.0, 140.0, 68.0),
          (594.0, 170.0, 54.0),
        ]) {
          canvas.drawCircle(Offset(x, y), r, white);
        }
        canvas.drawLine(
          const Offset(410, 236),
          const Offset(614, 236),
          _stroke(const Color(0xFFE0E0E0), 5),
        );
      case 'flower':
        canvas.save();
        canvas.translate(628, 262);
        canvas.rotate(math.sin(t * 1.5) * .12);
        for (var i = 0; i < 6; i++) {
          final a = i * math.pi / 3;
          canvas.drawCircle(
            Offset(math.cos(a) * 30, math.sin(a) * 30),
            24,
            _fill(const Color(0xFFFF80AB)),
          );
        }
        canvas.drawCircle(Offset.zero, 20, _fill(const Color(0xFFFFD54F)));
        canvas.restore();
    }
  }

  static void _bow(Canvas canvas, Offset c, Color color, double s) {
    final paint = _fill(color);
    for (final side in [-1.0, 1.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(c.dx, c.dy)
          ..lineTo(c.dx + side * 64 * s, c.dy - 34 * s)
          ..quadraticBezierTo(
            c.dx + side * 78 * s,
            c.dy,
            c.dx + side * 64 * s,
            c.dy + 34 * s,
          )
          ..close(),
        paint,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: 30 * s, height: 34 * s),
        Radius.circular(10 * s),
      ),
      _fill(Color.lerp(color, const Color(0xFF000000), .25)!),
    );
  }

  static void _star(
    Canvas canvas,
    Offset c,
    double r,
    Paint paint, {
    double inner = .45,
  }) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final radius = i.isEven ? r : r * inner;
      final a = -math.pi / 2 + i * math.pi / 5;
      final p = Offset(
        c.dx + math.cos(a) * radius,
        c.dy + math.sin(a) * radius,
      );
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), paint);
  }

  static Path _heart(double r) => Path()
    ..moveTo(0, r * .9)
    ..cubicTo(-r * 1.4, -r * .1, -r * .7, -r * 1.1, 0, -r * .4)
    ..cubicTo(r * .7, -r * 1.1, r * 1.4, -r * .1, 0, r * .9)
    ..close();
}
