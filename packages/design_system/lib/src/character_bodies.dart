import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'chatflex_theme.dart';
import 'octopus_look.dart';
import 'octopus_outfits.dart';

/// The characters a customer can pick instead of the octopus: a cat, a bear,
/// an anime character and cartoon people (woman, man, girl, boy). They share
/// the octopus's living face (eyes, brows, mouth, feelings), drawn by the
/// character painter on top of what is drawn here, in the same 1024-unit
/// space: the head is centred near (512, 470) so the face lands right.
class CharacterBodies {
  const CharacterBodies._();

  static const _cocoa = ChatFlexColors.cocoa;
  static const _ivory = ChatFlexColors.warmIvory;

  static Paint _fill(Color color) => Paint()..color = color;
  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// The torso under the head, for clipping clothes.
  static Path torso(OctopusLook look) {
    if (look.isPerson) {
      return Path()
        ..moveTo(360, 712)
        ..quadraticBezierTo(512, 680, 664, 712)
        ..quadraticBezierTo(730, 740, 738, 830)
        ..lineTo(748, 940)
        ..lineTo(276, 940)
        ..lineTo(286, 830)
        ..quadraticBezierTo(294, 740, 360, 712)
        ..close();
    }
    // Animals: a round, soft body.
    return Path()..addOval(
      Rect.fromCenter(center: const Offset(512, 800), width: 400, height: 300),
    );
  }

  /// Hair colour: anime hair takes the chosen colour; people have dark hair.
  static Color _hair(OctopusLook look) => switch (look.character) {
    'anime' => look.colors.middle,
    'haj' => const Color(0xFFEDEAE3),
    _ => const Color(0xFF2E2019),
  };

  static Color _hairShade(OctopusLook look) => switch (look.character) {
    'anime' => look.colors.shadow,
    'haj' => const Color(0xFFC9C3B8),
    _ => const Color(0xFF1C130E),
  };

  static const _gold = Color(0xFFF2C14E);
  static const _goldDeep = Color(0xFFB8860B);
  static const _indigo = Color(0xFF1E2A66);
  static const _indigoDeep = Color(0xFF121A45);
  static const _rida = Color(0xFFF7F3EA);
  static const _ridaShade = Color(0xFFD9D1C0);

  static bool _hijab(OctopusLook look) =>
      look.hat == 'hijab' && OctopusLook.hijabFits.contains(look.character);

  /// Clothes colour for people: the chosen colour.
  static OctopusSkin _clothes(OctopusLook look) => look.colors;

  /// Body, arms, tail and the hair that falls behind the head.
  /// [energy] makes the arms wave more; [point] (0..1) reaches toward
  /// [pointDir] while it shows something.
  static void back(
    Canvas canvas,
    OctopusLook look,
    double t, {
    required double energy,
    required double point,
    required Offset pointDir,
  }) {
    final (skin, skinShade) = look.toneColors;
    final fur = look.colors;
    final person = look.isPerson;

    // Arms: one each side, waving with the mood; one reaches when it points.
    final armColor = person ? _clothes(look).middle : fur.middle;
    final handColor = person ? skin : fur.light;
    final amp = 8 + 18 * energy;
    for (final side in [-1.0, 1.0]) {
      final shoulder = Offset(
        512 + side * (person ? 170 : 150),
        person ? 760 : 740,
      );
      final wave = math.sin(t * (1.6 + energy * 2) + side * 1.3);
      var hand = Offset(
        512 + side * (person ? 228 : 214) + wave * amp * side * .4,
        900 + math.cos(t * 1.8 + side) * amp * .4,
      );
      final pointing = point > .01 && side == (pointDir.dx >= 0 ? 1 : -1);
      if (pointing) {
        final reach = Offset(512 + pointDir.dx * 380, 560 + pointDir.dy * 240);
        hand = Offset.lerp(hand, reach, point)!;
      }
      final elbow = Offset(
        (shoulder.dx + hand.dx) / 2 + side * 26,
        (shoulder.dy + hand.dy) / 2 + 10,
      );
      canvas.drawPath(
        Path()
          ..moveTo(shoulder.dx, shoulder.dy)
          ..quadraticBezierTo(elbow.dx, elbow.dy, hand.dx, hand.dy),
        _stroke(armColor, 62),
      );
      canvas.drawCircle(hand, 34, _fill(handColor));
    }

    if (!person) {
      // A tail that swishes behind the body.
      final swish = math.sin(t * 2.2) * 30;
      if (look.character == 'cat') {
        canvas.drawPath(
          Path()
            ..moveTo(640, 860)
            ..cubicTo(780, 880, 800 + swish, 760, 740 + swish, 640),
          _stroke(fur.shadow, 46),
        );
      } else {
        canvas.drawCircle(const Offset(680, 900), 34, _fill(fur.shadow));
      }
    }

    // Body.
    final body = torso(look);
    if (person) {
      canvas.drawPath(
        body,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_clothes(look).light, _clothes(look).middle],
          ).createShader(const Rect.fromLTWH(276, 680, 472, 260)),
      );
      // Neck.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(466, 640, 92, 92),
          const Radius.circular(30),
        ),
        _fill(skinShade),
      );
      // A simple round collar.
      canvas.drawPath(
        Path()
          ..moveTo(450, 712)
          ..quadraticBezierTo(512, 772, 574, 712),
        _stroke(_clothes(look).shadow, 10),
      );
      _dress(canvas, look);
    } else {
      canvas.drawPath(
        body,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-.3, -.4),
            colors: [fur.light, fur.middle, fur.shadow],
            stops: const [0, .6, 1],
          ).createShader(const Rect.fromLTWH(312, 650, 400, 300)),
      );
      // A pale belly.
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(512, 830),
          width: 220,
          height: 170,
        ),
        _fill(_ivory.withValues(alpha: .7)),
      );
    }
    OctopusOutfits.outfit(
      canvas,
      look,
      t,
      body: body,
      shift: person ? 112 : 96,
    );
  }

  /// The head shape, ears, muzzle and nose (under the face).
  static void head(Canvas canvas, OctopusLook look, double t) {
    final fur = look.colors;
    switch (look.character) {
      case 'cat':
        for (final side in [-1.0, 1.0]) {
          final x = 512 + side * 150;
          final flick = math.sin(t * 1.3 + side * 2) * 5;
          canvas.drawPath(
            Path()
              ..moveTo(x - side * 80, 330)
              ..lineTo(x + side * 30, 188 + flick)
              ..lineTo(x + side * 96, 380)
              ..close(),
            _fill(fur.middle),
          );
          canvas.drawPath(
            Path()
              ..moveTo(x - side * 40, 330)
              ..lineTo(x + side * 28, 230 + flick)
              ..lineTo(x + side * 70, 350)
              ..close(),
            _fill(const Color(0xFFFFB3B3)),
          );
        }
        _furHead(canvas, fur, const Rect.fromLTWH(292, 270, 440, 400));
        _muzzle(canvas, const Color(0xFFFF8FA3), whiskers: true);
      case 'bear':
        for (final side in [-1.0, 1.0]) {
          final c = Offset(512 + side * 160, 300);
          canvas.drawCircle(c, 70, _fill(fur.middle));
          canvas.drawCircle(c, 40, _fill(fur.light));
        }
        _furHead(canvas, fur, const Rect.fromLTWH(292, 262, 440, 420));
        _muzzle(canvas, _cocoa, whiskers: false);
      default:
        final (skin, skinShade) = look.toneColors;
        // Ears.
        for (final side in [-1.0, 1.0]) {
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(512 + side * 202, 490),
              width: 64,
              height: 92,
            ),
            _fill(skinShade),
          );
        }
        final face = Rect.fromCenter(
          center: const Offset(512, 470),
          width: 404,
          height: look.character == 'anime' ? 420 : 440,
        );
        final shape = look.character == 'anime'
            // Anime faces narrow to a soft pointed chin.
            ? (Path()
                ..moveTo(face.left, face.top + 190)
                ..cubicTo(
                  face.left,
                  face.top - 20,
                  face.right,
                  face.top - 20,
                  face.right,
                  face.top + 190,
                )
                ..cubicTo(
                  face.right,
                  face.bottom - 90,
                  560,
                  face.bottom,
                  512,
                  face.bottom,
                )
                ..cubicTo(
                  464,
                  face.bottom,
                  face.left,
                  face.bottom - 90,
                  face.left,
                  face.top + 190,
                )
                ..close())
            : (Path()..addOval(face));
        canvas.drawPath(
          shape,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-.25, -.35),
              radius: .95,
              colors: [skin, skin, skinShade],
              stops: const [0, .62, 1],
            ).createShader(face),
        );
        // A small nose.
        canvas.drawPath(
          Path()
            ..moveTo(506, 492)
            ..quadraticBezierTo(498, 516, 516, 520),
          _stroke(skinShade, 8),
        );
    }
  }

  static void _furHead(Canvas canvas, OctopusSkin fur, Rect rect) {
    canvas.drawOval(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.3, -.4),
          radius: .95,
          colors: [fur.light, fur.middle, fur.shadow],
          stops: const [0, .62, 1],
        ).createShader(rect),
    );
  }

  static void _muzzle(Canvas canvas, Color nose, {required bool whiskers}) {
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(512, 566), width: 190, height: 120),
      _fill(_ivory.withValues(alpha: .85)),
    );
    canvas.drawPath(
      Path()
        ..moveTo(490, 512)
        ..lineTo(534, 512)
        ..quadraticBezierTo(512, 540, 512, 540)
        ..close(),
      _fill(nose),
    );
    if (whiskers) {
      final w = _stroke(_cocoa.withValues(alpha: .5), 5);
      for (final side in [-1.0, 1.0]) {
        for (final dy in [-10.0, 10.0]) {
          canvas.drawLine(
            Offset(512 + side * 96, 560 + dy * .5),
            Offset(512 + side * 210, 548 + dy * 2),
            w,
          );
        }
      }
    }
  }

  /// Long hair, pigtails or the hijab, behind the head.
  static void hairBehind(Canvas canvas, OctopusLook look, double t) {
    if (!look.isPerson) return;
    final hair = _fill(_hair(look));
    final sway = math.sin(t * 1.4) * 6;
    if (_hijab(look)) {
      final scarf = look.colors;
      canvas.drawPath(
        Path()
          ..moveTo(512, 196)
          ..cubicTo(260, 196, 236, 470, 270, 640)
          ..quadraticBezierTo(290, 800, 380, 830)
          ..lineTo(644, 830)
          ..quadraticBezierTo(734, 800, 754, 640)
          ..cubicTo(788, 470, 764, 196, 512, 196)
          ..close(),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [scarf.light, scarf.middle, scarf.shadow],
          ).createShader(const Rect.fromLTWH(236, 196, 552, 640)),
      );
      return;
    }
    switch (look.character) {
      case 'hajja':
        // The white rida wraps her from head to toe.
        canvas.drawPath(
          Path()
            ..moveTo(512, 190)
            ..cubicTo(250, 190, 226, 470, 262, 650)
            ..quadraticBezierTo(282, 840, 300, 950)
            ..lineTo(724, 950)
            ..quadraticBezierTo(742, 840, 762, 650)
            ..cubicTo(798, 470, 774, 190, 512, 190)
            ..close(),
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_rida, _rida, _ridaShade],
            ).createShader(const Rect.fromLTWH(226, 190, 572, 760)),
        );
        // Soft folds and the coloured woven stripe along its edge.
        final fold = _stroke(_ridaShade, 7);
        for (final side in [-1.0, 1.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(512 + side * 150, 720)
              ..quadraticBezierTo(
                512 + side * 190,
                830 + sway,
                512 + side * 170,
                940,
              ),
            fold,
          );
        }
        canvas.drawPath(
          Path()
            ..moveTo(304, 940)
            ..quadraticBezierTo(512, 900, 720, 940),
          _stroke(look.colors.middle, 16),
        );
      case 'tuareg':
        // The indigo turban, a big wrap around the head.
        canvas.drawOval(
          const Rect.fromLTRB(270, 196, 754, 724),
          _fill(_indigoDeep),
        );
      case 'woman' || 'bride':
        canvas.drawPath(
          Path()
            ..moveTo(512, 226)
            ..cubicTo(270, 226, 260, 440, 268, 620)
            ..quadraticBezierTo(272, 790 + sway, 330, 830 + sway)
            ..lineTo(694, 830 - sway)
            ..quadraticBezierTo(752, 790 - sway, 756, 620)
            ..cubicTo(764, 440, 754, 226, 512, 226)
            ..close(),
          hair,
        );
      case 'girl':
        for (final side in [-1.0, 1.0]) {
          final c = Offset(512 + side * 238, 430 + sway * side);
          canvas.drawCircle(c, 74, hair);
          canvas.drawCircle(
            Offset(512 + side * 196, 360),
            18,
            _fill(look.colors.middle),
          );
        }
      case 'anime':
        // Long spiky locks down the back.
        canvas.drawPath(
          Path()
            ..moveTo(300, 380)
            ..lineTo(270, 700 + sway)
            ..lineTo(340, 640)
            ..lineTo(360, 760 + sway)
            ..lineTo(420, 660)
            ..lineTo(604, 660)
            ..lineTo(664, 760 - sway)
            ..lineTo(684, 640)
            ..lineTo(754, 700 - sway)
            ..lineTo(724, 380)
            ..close(),
          hair,
        );
    }
  }

  /// Fringe and hair on top, and the man's beard (over the face).
  static void front(Canvas canvas, OctopusLook look, double t) {
    if (!look.isPerson) return;
    if (_hijab(look)) {
      // The front edge of the hijab framing the face.
      final scarf = look.colors;
      canvas.drawPath(
        Path()
          ..moveTo(300, 470)
          ..cubicTo(300, 250, 724, 250, 724, 470)
          ..lineTo(704, 470)
          ..cubicTo(696, 300, 328, 300, 320, 470)
          ..close(),
        _fill(scarf.middle),
      );
      canvas.drawPath(
        Path()
          ..moveTo(312, 450)
          ..cubicTo(318, 280, 706, 280, 712, 450),
        _stroke(scarf.shadow.withValues(alpha: .5), 6),
      );
      return;
    }
    final hair = _fill(_hair(look));
    final shade = _hairShade(look);
    switch (look.character) {
      case 'haj':
        // White hair at the sides under the chechia, a full white beard.
        for (final side in [-1.0, 1.0]) {
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(512 + side * 188, 380),
              width: 70,
              height: 120,
            ),
            hair,
          );
        }
        canvas.drawPath(
          Path()
            ..moveTo(316, 500)
            ..quadraticBezierTo(320, 740, 512, 770)
            ..quadraticBezierTo(704, 740, 708, 500)
            ..quadraticBezierTo(690, 640, 590, 636)
            ..quadraticBezierTo(512, 606, 434, 636)
            ..quadraticBezierTo(334, 640, 316, 500)
            ..close(),
          hair,
        );
        canvas.drawPath(
          Path()
            ..moveTo(512, 690)
            ..quadraticBezierTo(500, 730, 512, 756),
          _stroke(shade, 5),
        );
        // A thick white moustache.
        for (final side in [-1.0, 1.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(512, 528)
              ..quadraticBezierTo(512 + side * 40, 510, 512 + side * 82, 546)
              ..quadraticBezierTo(512 + side * 40, 540, 512, 540)
              ..close(),
            _fill(_hair(look)),
          );
        }
      case 'hajja':
        // The rida's front edge frames her face, gold coins on the brow.
        canvas.drawPath(
          Path()
            ..moveTo(296, 520)
            ..cubicTo(290, 240, 734, 240, 728, 520)
            ..lineTo(708, 520)
            ..cubicTo(700, 300, 324, 300, 316, 520)
            ..close(),
          _fill(_rida),
        );
        canvas.drawPath(
          Path()
            ..moveTo(306, 500)
            ..cubicTo(306, 270, 718, 270, 718, 500),
          _stroke(look.colors.middle, 10),
        );
        _coins(canvas, t, y: 318, spread: 150, count: 7);
      case 'bride':
        canvas.drawPath(
          Path()
            ..moveTo(312, 470)
            ..cubicTo(296, 230, 728, 230, 712, 470)
            ..quadraticBezierTo(660, 340, 540, 360)
            ..quadraticBezierTo(420, 330, 360, 400)
            ..quadraticBezierTo(320, 430, 312, 470)
            ..close(),
          hair,
        );
        // The gold head piece across the brow and big gold earrings.
        _coins(canvas, t, y: 300, spread: 170, count: 9);
        canvas.drawCircle(const Offset(512, 270), 24, _fill(_gold));
        canvas.drawCircle(
          const Offset(512, 270),
          11,
          _fill(look.colors.middle),
        );
        final swing = math.sin(t * 2.1) * 6;
        for (final side in [-1.0, 1.0]) {
          final c = Offset(512 + side * 206 + swing, 572);
          canvas.drawCircle(c, 26, _stroke(_gold, 9));
          canvas.drawCircle(c + const Offset(0, 26), 9, _fill(_gold));
        }
      case 'man':
        canvas.drawPath(
          Path()
            ..moveTo(310, 450)
            ..cubicTo(290, 170, 734, 170, 714, 450)
            ..quadraticBezierTo(704, 372, 660, 356)
            ..quadraticBezierTo(600, 320, 520, 336)
            ..quadraticBezierTo(440, 318, 384, 350)
            ..quadraticBezierTo(322, 372, 310, 450)
            ..close(),
          hair,
        );
        // A short beard along the jaw and a moustache.
        canvas.drawPath(
          Path()
            ..moveTo(318, 520)
            ..quadraticBezierTo(330, 690, 512, 700)
            ..quadraticBezierTo(694, 690, 706, 520)
            ..quadraticBezierTo(690, 640, 590, 640)
            ..quadraticBezierTo(512, 606, 434, 640)
            ..quadraticBezierTo(334, 640, 318, 520)
            ..close(),
          _fill(shade.withValues(alpha: .85)),
        );
        canvas.drawPath(
          Path()
            ..moveTo(462, 534)
            ..quadraticBezierTo(512, 512, 562, 534)
            ..quadraticBezierTo(512, 526, 462, 534)
            ..close(),
          _stroke(shade, 12),
        );
      case 'boy':
        final fringe = Path()
          ..moveTo(312, 430)
          ..cubicTo(300, 220, 724, 220, 712, 430)
          ..lineTo(670, 360)
          ..lineTo(630, 392)
          ..lineTo(590, 344)
          ..lineTo(540, 384)
          ..lineTo(496, 340)
          ..lineTo(446, 386)
          ..lineTo(404, 346)
          ..lineTo(360, 392)
          ..close();
        canvas.drawPath(fringe, hair);
      case 'girl' || 'woman':
        canvas.drawPath(
          Path()
            ..moveTo(312, 470)
            ..cubicTo(296, 230, 728, 230, 712, 470)
            ..quadraticBezierTo(660, 340, 540, 360)
            ..quadraticBezierTo(420, 330, 360, 400)
            ..quadraticBezierTo(320, 430, 312, 470)
            ..close(),
          hair,
        );
      case 'anime':
        final spikes = Path()..moveTo(300, 470);
        spikes.cubicTo(270, 180, 754, 180, 724, 470);
        const points = [
          (690.0, 330.0),
          (660.0, 420.0),
          (620.0, 320.0),
          (580.0, 410.0),
          (540.0, 316.0),
          (496.0, 420.0),
          (450.0, 318.0),
          (410.0, 410.0),
          (366.0, 326.0),
          (336.0, 430.0),
        ];
        for (final (x, y) in points) {
          spikes.lineTo(x, y);
        }
        spikes.close();
        canvas.drawPath(spikes, hair);
        // A shine across the hair.
        canvas.drawPath(
          Path()
            ..moveTo(380, 262)
            ..quadraticBezierTo(512, 228, 640, 262),
          _stroke(_ivory.withValues(alpha: .35), 14),
        );
        // A tuft that bounces.
        canvas.drawPath(
          Path()
            ..moveTo(520, 214)
            ..quadraticBezierTo(560, 140 + math.sin(t * 3) * 10, 600, 170),
          _stroke(_hair(look), 18),
        );
    }
  }

  /// What goes over the face: the tuareg's veil, the grandmother's tattoo.
  static void overFace(Canvas canvas, OctopusLook look, double t) {
    switch (look.character) {
      case 'tuareg':
        // Only the eyes show through the indigo wrap.
        final wrap = Path()
          ..fillType = PathFillType.evenOdd
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTRB(278, 200, 746, 730),
              const Radius.circular(200),
            ),
          )
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTRB(326, 398, 698, 506),
              const Radius.circular(54),
            ),
          );
        canvas.drawPath(
          wrap,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF34449A), _indigo, _indigoDeep],
            ).createShader(const Rect.fromLTRB(278, 200, 746, 730)),
        );
        // The folds of the wrap, and the veil moving as it talks.
        final fold = _stroke(const Color(0xFF5566B8).withValues(alpha: .5), 8);
        for (final y in [262.0, 318.0, 370.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(312, y + 30)
              ..quadraticBezierTo(512, y - 30, 712, y + 30),
            fold,
          );
        }
        for (final y in [570.0, 640.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(330, y)
              ..quadraticBezierTo(512, y + 40, 694, y),
            fold,
          );
        }
        // A tail of the wrap hanging on the side.
        final sway = math.sin(t * 1.6) * 10;
        canvas.drawPath(
          Path()
            ..moveTo(700, 560)
            ..quadraticBezierTo(780 + sway, 680, 750 + sway, 820),
          _stroke(_indigo, 40),
        );
      case 'hajja':
        // The old tattoo on the chin: a line of small marks.
        final ink = _fill(const Color(0xFF2F6F6A).withValues(alpha: .8));
        canvas.drawRect(const Rect.fromLTWH(509, 618, 6, 46), ink);
        for (final (x, y) in const [
          (494.0, 632.0),
          (530.0, 632.0),
          (512.0, 676.0),
        ]) {
          canvas.drawCircle(Offset(x, y), 6, ink);
        }
    }
  }

  /// A row of gold coins hanging across the brow.
  static void _coins(
    Canvas canvas,
    double t, {
    required double y,
    required double spread,
    required int count,
  }) {
    final chain = Path()..moveTo(512 - spread, y + 40);
    chain.quadraticBezierTo(512, y - 20, 512 + spread, y + 40);
    canvas.drawPath(chain, _stroke(_goldDeep, 6));
    for (var i = 0; i < count; i++) {
      final f = i / (count - 1);
      final x = 512 - spread + 2 * spread * f;
      // On the curve: y at the ends is y+40, in the middle about y+10.
      final cy = y + 40 - 60 * f * (1 - f) * 2 + 20;
      final swing = math.sin(t * 2 + i) * 3;
      canvas.drawCircle(Offset(x + swing, cy), 13, _fill(_gold));
      canvas.drawCircle(Offset(x + swing, cy), 13, _stroke(_goldDeep, 3));
    }
  }

  /// Traditional touches on the clothes: the haj's white jard over one
  /// shoulder, the bride's gold embroidery.
  static void _dress(Canvas canvas, OctopusLook look) {
    switch (look.character) {
      case 'haj':
        final jard = Path()
          ..moveTo(316, 740)
          ..quadraticBezierTo(400, 700, 476, 708)
          ..lineTo(748, 940)
          ..lineTo(560, 940)
          ..quadraticBezierTo(400, 840, 286, 830)
          ..close();
        canvas.drawPath(
          jard,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_rida, _ridaShade],
            ).createShader(const Rect.fromLTWH(286, 700, 462, 240)),
        );
        final fold = _stroke(_ridaShade, 6);
        for (final d in [0.0, 50.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(360 + d, 760 + d * .3)
              ..quadraticBezierTo(520 + d, 820, 640 + d * .6, 930),
            fold,
          );
        }
      case 'bride':
        final gold = _stroke(_gold, 12);
        canvas.drawPath(
          Path()
            ..moveTo(420, 712)
            ..lineTo(512, 830)
            ..lineTo(604, 712),
          gold,
        );
        for (var i = 0; i < 4; i++) {
          canvas.drawCircle(Offset(512, 860 + i * 22.0), 7, _fill(_gold));
        }
        for (final side in [-1.0, 1.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(512 + side * 160, 760)
              ..quadraticBezierTo(512 + side * 200, 850, 512 + side * 190, 936),
            _stroke(_gold, 8),
          );
        }
    }
  }
}
