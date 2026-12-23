import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'character_bodies.dart';
import 'chatflex_theme.dart';
import 'octopus_look.dart';
import 'octopus_outfits.dart';

/// What the octopus is doing, which sets its eyes, mouth and body language.
enum OctopusMood { idle, listening, thinking, speaking, resting }

/// How the octopus feels about what is being said, on top of what it is
/// doing: its brows, eyes, smile and body follow it (it laughs with a joke,
/// looks sad with bad news, lights up with good news).
enum OctopusFeeling {
  neutral,
  happy,
  laughing,
  surprised,
  sad,
  caring,
  thinking,
  excited;

  /// The feeling the voice chat asked for by name, or neutral.
  static OctopusFeeling byName(String? name) => OctopusFeeling.values
      .firstWhere((f) => f.name == name, orElse: () => OctopusFeeling.neutral);
}

/// The ChatFlex octopus as a living character: it breathes, blinks, looks
/// around, leans in while listening, looks up while thinking and moves its
/// mouth with the voice while speaking.
///
/// [mouth] is read every frame (0 closed, 1 wide open), so the lips follow
/// the real loudness of the voice that is playing.
class OctopusCharacter extends StatefulWidget {
  const OctopusCharacter({
    super.key,
    required this.mood,
    this.level = 0,
    this.mouth,
    this.size = 240,
    this.pointAt,
    this.feeling = OctopusFeeling.neutral,
    this.look = OctopusLook.classic,
  });

  /// «أخطبوطي»: the customer's colour, clothes, hat, glasses and style.
  final OctopusLook look;

  final OctopusMood mood;

  /// How it feels (happy, laughing, sad…), shown on its face.
  final OctopusFeeling feeling;

  /// Microphone loudness while listening, 0 to 1.
  final double level;
  final double Function()? mouth;
  final double size;

  /// «ورّيني»: the direction of something it shows (x and y from -1 to 1).
  /// It rises a little, reaches an arm that way and looks at it.
  final Offset? pointAt;

  /// Widget tests that wait for animations to settle turn this off (see
  /// `test/flutter_test_config.dart`); the octopus then holds still.
  static bool animate = true;

  @override
  State<OctopusCharacter> createState() => _OctopusCharacterState();
}

class _OctopusCharacterState extends State<OctopusCharacter>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _pose = _Pose();
  Duration _last = Duration.zero;
  final _random = math.Random();
  double _nextBlink = 1.4;
  double _blinkStart = -1;
  double _nextGlance = 2;
  Offset _glance = Offset.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    if (OctopusCharacter.animate) _ticker.start();
  }

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, .1);
    _last = elapsed;
    final t = elapsed.inMicroseconds / 1e6;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final feeling = widget.feeling;
    // «Thinking» as a feeling looks up and squints like the thinking mood,
    // except while it talks (then the mouth must keep moving).
    final mood =
        feeling == OctopusFeeling.thinking &&
            widget.mood != OctopusMood.speaking &&
            widget.mood != OctopusMood.resting
        ? OctopusMood.thinking
        : widget.mood;

    // Blinks every few seconds, sometimes twice.
    if (t >= _nextBlink) {
      _blinkStart = t;
      _nextBlink =
          t +
          (_random.nextDouble() < .18 ? .32 : 2.6 + _random.nextDouble() * 2.8);
    }
    final blinkPhase = (t - _blinkStart) / .16;
    final blink = blinkPhase >= 0 && blinkPhase <= 1
        ? math.sin(blinkPhase * math.pi)
        : 0.0;

    // Where the eyes look.
    if (t >= _nextGlance) {
      _nextGlance = t + 1.2 + _random.nextDouble() * 2.4;
      _glance = Offset(
        (_random.nextDouble() * 2 - 1) * .8,
        (_random.nextDouble() * 2 - 1) * .5,
      );
    }
    final gaze = switch (mood) {
      OctopusMood.listening => const Offset(0, .25),
      OctopusMood.thinking => Offset(
        .55 + .2 * math.sin(t * 1.3),
        -.75 + .1 * math.cos(t * 1.3),
      ),
      OctopusMood.speaking => Offset(_glance.dx * .25, .1 + _glance.dy * .15),
      OctopusMood.resting => const Offset(0, .45),
      OctopusMood.idle => _glance,
    };

    final point = widget.pointAt;
    final looking = point == null
        ? gaze
        : Offset(point.dx.clamp(-1.0, 1.0), point.dy.clamp(-1.0, 1.0));
    final mouthTarget = mood == OctopusMood.speaking
        ? (widget.mouth?.call() ?? 0).clamp(0.0, 1.0)
        : 0.0;
    final lean = mood == OctopusMood.listening ? 1.0 : 0.0;
    final energy =
        switch (mood) {
          OctopusMood.speaking => 1.0,
          OctopusMood.listening => .55 + widget.level * .6,
          OctopusMood.thinking => .45,
          OctopusMood.idle => .5,
          OctopusMood.resting => .25,
        } *
        switch (feeling) {
          OctopusFeeling.excited || OctopusFeeling.laughing => 1.35,
          OctopusFeeling.sad => .55,
          OctopusFeeling.caring => .8,
          _ => 1.0,
        };
    // Face targets: smile (-1 frown … 1 big smile), sad brows, wide eyes,
    // laughing eyes (closed happy arcs) and a soft caring look.
    final (joy, sad, wide, laugh, soft) = switch (feeling) {
      OctopusFeeling.neutral ||
      OctopusFeeling.thinking => (0.0, 0.0, 0.0, 0.0, 0.0),
      OctopusFeeling.happy => (1.0, 0.0, .15, 0.0, 0.0),
      OctopusFeeling.laughing => (1.0, 0.0, 0.0, 1.0, 0.0),
      OctopusFeeling.excited => (1.0, 0.0, .7, 0.0, 0.0),
      OctopusFeeling.surprised => (0.0, 0.0, 1.0, 0.0, 0.0),
      OctopusFeeling.sad => (-1.0, 1.0, 0.0, 0.0, 0.0),
      OctopusFeeling.caring => (.45, .45, 0.0, 0.0, 1.0),
    };
    final lid = switch (mood) {
      OctopusMood.resting => .55,
      OctopusMood.thinking => .18,
      _ => soft * .22 + sad * .12,
    };

    double ease(double from, double to, double speed) =>
        from + (to - from) * (1 - math.exp(-speed * dt));
    setState(() {
      _pose
        ..time = reduced ? 0 : t
        ..blink = reduced ? 0 : blink
        ..gaze = Offset(
          ease(_pose.gaze.dx, looking.dx, 9),
          ease(_pose.gaze.dy, looking.dy, 9),
        )
        ..point = ease(_pose.point, point == null ? 0 : 1, 5)
        ..pointDir = point ?? _pose.pointDir
        // Lips open fast and close a little slower, like a real mouth.
        ..mouth = ease(
          _pose.mouth,
          mouthTarget,
          mouthTarget > _pose.mouth ? 28 : 16,
        )
        ..lid = ease(_pose.lid, lid, 6)
        ..lean = ease(_pose.lean, lean, 5)
        ..level = ease(_pose.level, widget.level, 14)
        ..energy = ease(_pose.energy, energy, 4)
        ..happy = ease(
          _pose.happy,
          joy > 0
              ? 1
              : mood == OctopusMood.speaking || mood == OctopusMood.idle
              ? 1
              : .4,
          3,
        )
        ..joy = ease(_pose.joy, joy, 5)
        ..sad = ease(_pose.sad, sad, 4)
        ..wide = ease(_pose.wide, wide, 10)
        ..laugh = ease(_pose.laugh, laugh, 8)
        ..soft = ease(_pose.soft, soft, 4);
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.size,
    height: widget.size * 1.2,
    child: RepaintBoundary(
      child: CustomPaint(painter: _OctopusPainter(_pose.copy(), widget.look)),
    ),
  );
}

class _Pose {
  double time = 0;
  double blink = 0;
  Offset gaze = Offset.zero;
  double mouth = 0;
  double lid = 0;
  double lean = 0;
  double level = 0;
  double energy = .5;
  double happy = 1;
  double joy = 0;
  double sad = 0;
  double wide = 0;
  double laugh = 0;
  double soft = 0;
  double point = 0;
  Offset pointDir = const Offset(1, -.3);

  _Pose copy() => _Pose()
    ..point = point
    ..pointDir = pointDir
    ..time = time
    ..blink = blink
    ..gaze = gaze
    ..mouth = mouth
    ..lid = lid
    ..lean = lean
    ..level = level
    ..energy = energy
    ..happy = happy
    ..joy = joy
    ..sad = sad
    ..wide = wide
    ..laugh = laugh
    ..soft = soft;
}

/// Drawn in the 1024-unit space of the app icon artwork so the character
/// matches the icon exactly.
class _OctopusPainter extends CustomPainter {
  _OctopusPainter(this.p, this.look) : skin = look.colors;
  final _Pose p;
  final OctopusLook look;
  final OctopusSkin skin;

  Color get _head1 => skin.light;
  Color get _head2 => skin.middle;
  Color get _head3 => skin.shadow;
  Color get _arm => skin.arm;
  static const _ivory = ChatFlexColors.warmIvory;
  static const _cocoa = ChatFlexColors.cocoa;

  @override
  void paint(Canvas canvas, Size size) {
    // Visible part of the artwork: x 230..794, y 150..950 → keep aspect.
    // Tall ears, antennas, hats and the ninja's knot need a little more room.
    final top = switch ((look.style, look.hat)) {
      _ when look.character == 'haj' && look.hat == 'none' => 130.0,
      _ when !look.isOctopus => switch (look.hat) {
        'none' ||
        'flower' ||
        'hijab' => look.character == 'cat' ? 170.0 : 180.0,
        _ => 100.0,
      },
      ('bunny', _) => 30.0,
      ('robot' || 'alien', _) => 66.0,
      (_, 'none' || 'flower') => 150.0,
      _ => 66.0,
    };
    final right = look.isOctopus && look.style == 'ninja'
        ? 856.0
        : look.hat == 'cap'
        ? 812.0
        : 804.0;
    final box = Rect.fromLTRB(1024 - right, top, right, 940);
    final scale = math.min(size.width / box.width, size.height / box.height);
    canvas.save();
    canvas.translate(
      (size.width - box.width * scale) / 2,
      (size.height - box.height * scale) / 2,
    );
    canvas.scale(scale);
    canvas.translate(-box.left, -box.top);

    final t = p.time;
    final breathe = math.sin(t * 1.7);
    // Rises a little while pointing at something it shows.
    final bob =
        breathe * 7 * (.6 + .4 * p.energy) -
        p.lean * 10 -
        p.point * 26 +
        math.sin(t * 15) * 7 * p.laugh +
        p.sad * 14 -
        p.wide * 12;

    // Soft shadow on the "floor".
    canvas.drawOval(
      Rect.fromCenter(
        center: const Offset(512, 915),
        width: 380 - bob * 2,
        height: 34,
      ),
      Paint()
        ..color = const Color(0xFF000000).withValues(alpha: .28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );

    canvas.save();
    canvas.translate(0, bob);
    if (look.isOctopus) {
      _arms(canvas, t);
    } else {
      CharacterBodies.back(
        canvas,
        look,
        t,
        energy: p.energy,
        point: p.point,
        pointDir: p.pointDir,
      );
    }

    // The head leans in and tilts a little while listening.
    final tilt = p.lean * .05 * math.sin(t * .9) + .015 * math.sin(t * .6);
    final squash = 1 + .018 * breathe + p.mouth * .02 + p.level * .03;
    canvas.save();
    canvas.translate(512, 640);
    canvas.rotate(tilt);
    canvas.scale(1 / math.sqrt(squash) * (1 + p.lean * .03), squash);
    canvas.translate(-512, -640);
    OctopusOutfits.behind(canvas, look, t);
    if (look.isOctopus) {
      _head(canvas);
      OctopusOutfits.onHead(canvas, look, t);
    } else {
      CharacterBodies.hairBehind(canvas, look, t);
      CharacterBodies.head(canvas, look, t);
      CharacterBodies.front(canvas, look, t);
    }
    _face(canvas, t);
    if (!look.isOctopus) CharacterBodies.overFace(canvas, look, t);
    OctopusOutfits.front(canvas, look, t);
    canvas.restore();
    canvas.restore();
    canvas.restore();
  }

  void _arms(Canvas canvas, double t) {
    final paint = Paint()
      ..color = _arm
      ..style = PaintingStyle.stroke
      ..strokeWidth = 58
      ..strokeCap = StrokeCap.round;
    final tip = Paint()..color = _arm;
    const arms = [
      [390.0, 600.0, 380.0, 720.0, 300.0, 720.0, 290.0, 800.0],
      [465.0, 620.0, 465.0, 740.0, 420.0, 780.0, 440.0, 860.0],
      [559.0, 620.0, 559.0, 740.0, 604.0, 780.0, 584.0, 860.0],
      [634.0, 600.0, 644.0, 720.0, 724.0, 720.0, 734.0, 800.0],
    ];
    final amp = 10 + 26 * p.energy;
    final speed = 1.4 + 2.2 * p.energy;
    for (var i = 0; i < arms.length; i++) {
      final a = arms[i];
      final side = i < 2 ? -1.0 : 1.0;
      final wave = math.sin(t * speed + i * 1.7);
      final wave2 = math.cos(t * speed * .8 + i * 2.3);
      var end = Offset(a[6] + wave * amp * side, a[7] + wave2 * amp * .45);
      var c1 = Offset(a[2] + wave2 * amp * .35, a[3]);
      var c2 = Offset(a[4] + wave * amp * .7, a[5] + wave2 * amp * .3);
      // The outer arm on the side it points to reaches up and out.
      final pointing = p.point > .01 && i == (p.pointDir.dx >= 0 ? 3 : 0);
      if (pointing) {
        final dir = p.pointDir;
        final wiggle = math.sin(t * 3.1) * 6;
        final reach = Offset(
          512 + dir.dx * 360 + wiggle,
          470 + dir.dy * 230 - wiggle,
        );
        final bend = Offset(a[0] + dir.dx * 150, a[1] + 40 + dir.dy * 60);
        Offset mix(Offset from, Offset to) => Offset.lerp(from, to, p.point)!;
        end = mix(end, reach);
        c1 = mix(c1, Offset(a[0] + dir.dx * 60, a[1] + 70));
        c2 = mix(c2, bend);
      }
      final path = Path()
        ..moveTo(a[0], a[1])
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
      canvas.drawPath(path, paint);
      canvas.drawCircle(end, 36, tip);
    }
  }

  void _head(Canvas canvas) {
    final head = Path()
      ..moveTo(290, 540)
      ..cubicTo(280, 340, 380, 190, 512, 190)
      ..cubicTo(644, 190, 744, 340, 734, 540)
      ..quadraticBezierTo(730, 640, 640, 640)
      ..lineTo(384, 640)
      ..quadraticBezierTo(294, 640, 290, 540)
      ..close();
    canvas.drawPath(
      head,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_head1, _head2, _head3],
          stops: [0, .5, 1],
        ).createShader(const Rect.fromLTWH(280, 190, 460, 450)),
    );
    // Rim light along the bottom edge gives the dome volume.
    canvas.drawPath(
      head,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -.35),
          radius: .9,
          colors: [Color(0x00000000), Color(0x22000000)],
          stops: [.7, 1],
        ).createShader(const Rect.fromLTWH(280, 190, 460, 450)),
    );
    canvas.save();
    canvas.translate(430, 300);
    canvas.rotate(-25 * math.pi / 180);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 140, height: 76),
      Paint()..color = _ivory.withValues(alpha: .22),
    );
    canvas.restore();
  }

  void _face(Canvas canvas, double t) {
    // Cheeks glow a little when it is happy to talk.
    final blush = Paint()
      ..color = const Color(0xFFFF8A80).withValues(
        alpha: (.16 + .12 * p.happy + .14 * p.soft + .1 * p.laugh).clamp(0, 1),
      )
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(372, 545), width: 74, height: 40),
      blush,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(652, 545), width: 74, height: 40),
      blush,
    );

    // Eyebrows: raised while listening, one up while thinking.
    final brow = Paint()
      ..color = _cocoa.withValues(alpha: .85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 13
      ..strokeCap = StrokeCap.round;
    final thinking = p.lid > .1 && p.lid < .4 ? 1.0 : 0.0;
    for (final (x, side) in [(436.0, -1.0), (588.0, 1.0)]) {
      final raise =
          p.lean * 14 +
          (side > 0 ? thinking * 18 : -thinking * 4) +
          p.wide * 22 +
          p.joy.clamp(0, 1) * 4;
      final y = 376 - raise;
      // Sad and caring: the inner ends (toward the middle) go up.
      final inner = p.sad * 20;
      final leftLift = side < 0 ? 0.0 : inner;
      final rightLift = side < 0 ? inner : 0.0;
      canvas.drawPath(
        Path()
          ..moveTo(x - 34, y + 8 - side * 4 - leftLift + p.sad * 6)
          ..quadraticBezierTo(
            x,
            y - 10 - p.wide * 6,
            x + 34,
            y + 8 + side * 4 - rightLift + p.sad * 6,
          ),
        brow,
      );
    }

    final close = (p.blink + p.lid).clamp(0.0, 1.0);
    for (final x in [436.0, 588.0]) {
      if (p.laugh > .5) {
        _laughingEye(canvas, Offset(x, 455));
      } else {
        _eye(canvas, Offset(x, 455), close);
      }
    }
    _mouth(canvas);
  }

  /// Laughing: the eyes squeeze into happy arcs.
  void _laughingEye(Canvas canvas, Offset center) {
    canvas.drawPath(
      Path()
        ..moveTo(center.dx - 42, center.dy + 12)
        ..quadraticBezierTo(
          center.dx,
          center.dy - 30,
          center.dx + 42,
          center.dy + 12,
        ),
      Paint()
        ..color = _cocoa
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round,
    );
  }

  /// People and animals have smaller eyes than the octopus; anime eyes are
  /// big and tall with a coloured iris.
  double get _eyeScale => switch (look.character) {
    'octopus' => 1.0,
    'anime' => .92,
    'cat' || 'bear' => .78,
    _ => .7,
  };

  void _eye(Canvas canvas, Offset center, double close) {
    final s = _eyeScale;
    if (s == 1) return _drawEye(canvas, center, close);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(s, look.character == 'anime' ? s * 1.2 : s);
    canvas.translate(-center.dx, -center.dy);
    _drawEye(canvas, center, close);
    canvas.restore();
  }

  void _drawEye(Canvas canvas, Offset center, double close) {
    final radius = 54.0 + 7 * p.wide;
    final open = 1 - close;
    if (open < .08) {
      canvas.drawPath(
        Path()
          ..moveTo(center.dx - 44, center.dy + 4)
          ..quadraticBezierTo(
            center.dx,
            center.dy + 22,
            center.dx + 44,
            center.dy + 4,
          ),
        Paint()
          ..color = _cocoa
          ..style = PaintingStyle.stroke
          ..strokeWidth = 12
          ..strokeCap = StrokeCap.round,
      );
      return;
    }
    canvas.save();
    // The upper lid comes down: clip the eye from the top.
    final top = center.dy - radius + 2 * radius * close;
    canvas.clipRect(
      Rect.fromLTRB(
        center.dx - radius - 2,
        top,
        center.dx + radius + 2,
        center.dy + radius + 2,
      ),
    );
    canvas.drawCircle(center, radius, Paint()..color = _ivory);
    final gaze = Offset(p.gaze.dx * 18, p.gaze.dy * 16);
    final pupil = center + const Offset(8, -8) * .5 + gaze;
    final pupilRadius = 27 + p.level * 4 - p.wide * 5;
    if (look.character == 'anime') {
      canvas.drawCircle(pupil, pupilRadius * 1.6, Paint()..color = skin.middle);
      canvas.drawCircle(
        pupil + const Offset(0, 10),
        pupilRadius * 1.1,
        Paint()..color = skin.light.withValues(alpha: .6),
      );
    }
    canvas.drawCircle(pupil, pupilRadius, Paint()..color = _cocoa);
    canvas.drawCircle(
      pupil + const Offset(10, -11),
      9,
      Paint()..color = _ivory,
    );
    canvas.drawCircle(
      pupil + const Offset(-9, 10),
      4,
      Paint()..color = _ivory.withValues(alpha: .7),
    );
    canvas.restore();
    if (close > .02) {
      canvas.drawLine(
        Offset(center.dx - radius * .92, top),
        Offset(center.dx + radius * .92, top),
        Paint()
          ..color = (look.isPerson ? look.toneColors.$2 : _head3).withValues(
            alpha: .7,
          )
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _mouth(Canvas canvas) {
    const center = Offset(512, 556);
    // Laughing with its mouth open even between words; surprised: a small «o».
    final open = math.max(
      p.mouth,
      p.laugh * (.38 + .12 * math.sin(p.time * 15)),
    );
    if (open < .04 && p.wide > .6 && p.joy < .5) {
      canvas.drawOval(
        Rect.fromCenter(
          center: center + const Offset(0, 8),
          width: 34 + 10 * p.wide,
          height: 40 + 12 * p.wide,
        ),
        Paint()..color = _cocoa,
      );
      return;
    }
    if (open < .04) {
      // A frown when sad, a bigger smile when happy.
      final smile = p.joy < 0
          ? 30 * p.joy
          : (18 + 12 * p.happy) * (1 + .45 * p.joy);
      canvas.drawPath(
        Path()
          ..moveTo(center.dx - 36, center.dy - 8)
          ..quadraticBezierTo(
            center.dx,
            center.dy - 8 + smile,
            center.dx + 36,
            center.dy - 8,
          ),
        Paint()
          ..color = _cocoa
          ..style = PaintingStyle.stroke
          ..strokeWidth = 16
          ..strokeCap = StrokeCap.round,
      );
      return;
    }
    // Open mouth: wider for loud vowels, rounder for soft ones.
    final width = 64 + 40 * open;
    final height = 14 + 74 * open;
    final rect = Rect.fromCenter(
      center: center + Offset(0, height * .22),
      width: width,
      height: height,
    );
    final mouth = Path()
      ..moveTo(rect.left, rect.top + height * .18)
      ..quadraticBezierTo(
        rect.center.dx,
        rect.top - 6,
        rect.right,
        rect.top + height * .18,
      )
      ..quadraticBezierTo(
        rect.right + 2,
        rect.bottom,
        rect.center.dx,
        rect.bottom,
      )
      ..quadraticBezierTo(
        rect.left - 2,
        rect.bottom,
        rect.left,
        rect.top + height * .18,
      )
      ..close();
    canvas.drawPath(mouth, Paint()..color = _cocoa);
    canvas.save();
    canvas.clipPath(mouth);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(rect.center.dx, rect.bottom - height * .12),
        width: width * .7,
        height: height * .55,
      ),
      Paint()..color = const Color(0xFFE5736A),
    );
    if (open > .35) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(rect.center.dx, rect.top + 4),
            width: width * .55,
            height: 12,
          ),
          const Radius.circular(6),
        ),
        Paint()..color = _ivory.withValues(alpha: .92),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OctopusPainter oldDelegate) => true;
}
