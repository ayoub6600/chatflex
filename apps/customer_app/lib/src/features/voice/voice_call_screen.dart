import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

enum _VoiceState { listening, thinking, speaking }

class VoiceCallScreen extends StatefulWidget {
  const VoiceCallScreen({super.key});
  @override
  State<VoiceCallScreen> createState() => _VoiceCallScreenState();
}

class _VoiceCallScreenState extends State<VoiceCallScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  _VoiceState _state = _VoiceState.listening;
  bool _muted = false;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    )..repeat();
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = _muted
        ? 'الصوت مكتوم · معاينة'
        : switch (_state) {
            _VoiceState.listening => 'نسمع فيك',
            _VoiceState.thinking => 'نفكر معاك',
            _VoiceState.speaking => 'نتكلم معاك',
          };
    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      ChatFlexColors.orange.withValues(alpha: .025),
                      ChatFlexColors.orange.withValues(alpha: .16),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
              child: Column(
                children: [
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: 120,
                          height: 120,
                          child: Semantics(
                            label: 'الأخطبوط المتحرك، $status، معاينة فقط',
                            image: true,
                            child: AnimatedBuilder(
                              animation: _animation,
                              builder: (context, _) => CustomPaint(
                                size: const Size(200, 200),
                                painter: _OrbPainter(
                                  MediaQuery.disableAnimationsOf(context)
                                      ? 0
                                      : _animation.value,
                                  _state,
                                  _muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: .94),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 240),
                          child: Text(
                            status,
                            key: ValueKey(status),
                            style: TextStyle(
                              color: scheme.onSurface,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          'معاينة فقط · الصوت غير متصل',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: .94),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: scheme.outline.withValues(alpha: .25),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        PopupMenuButton<_VoiceState>(
                          tooltip: 'حالات الحركة التجريبية',
                          initialValue: _state,
                          onSelected: (value) => setState(() => _state = value),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: _VoiceState.listening,
                              child: Text('استماع'),
                            ),
                            PopupMenuItem(
                              value: _VoiceState.thinking,
                              child: Text('تفكير'),
                            ),
                            PopupMenuItem(
                              value: _VoiceState.speaking,
                              child: Text('كلام'),
                            ),
                          ],
                          child: IgnorePointer(
                            child: _Control(
                              icon: Icons.graphic_eq_rounded,
                              label: 'الحركة',
                              color: scheme.surfaceContainerHighest,
                              foregroundColor: scheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 20),
                        _Control(
                          icon: _muted
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          label: _muted ? 'إلغاء الكتم' : 'كتم',
                          color: scheme.surfaceContainerHighest,
                          foregroundColor: scheme.onSurface,
                          onPressed: () => setState(() => _muted = !_muted),
                        ),
                        const SizedBox(width: 20),
                        _Control(
                          icon: Icons.close_rounded,
                          label: 'إغلاق',
                          color: scheme.onSurface,
                          foregroundColor: scheme.surface,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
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

class _OrbPainter extends CustomPainter {
  _OrbPainter(this.progress, this.state, this.muted);
  final double progress;
  final _VoiceState state;
  final bool muted;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 200, size.height / 200);
    const center = Offset(100, 100);
    final phase = progress * 2 * math.pi;
    final strength = muted
        ? .15
        : switch (state) {
            _VoiceState.listening => .55,
            _VoiceState.thinking => .35,
            _VoiceState.speaking => 1.0,
          };
    final tempo = switch (state) {
      _VoiceState.listening => 1.0,
      _VoiceState.thinking => 1.0,
      _VoiceState.speaking => 3.0,
    };
    final motion = phase * tempo;
    final movement = math.sin(motion) * 6 * strength;
    canvas.drawCircle(
      center,
      68 + 3 * strength * math.sin(motion),
      Paint()..color = ChatFlexColors.orange.withValues(alpha: .045),
    );

    if (!muted && state == _VoiceState.listening) {
      for (var i = 0; i < 2; i++) {
        final pulse = (progress + i / 2) % 1;
        canvas.drawCircle(
          center,
          70 + pulse * 21,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = ChatFlexColors.orange.withValues(
              alpha: .18 * (1 - pulse),
            ),
        );
      }
    }
    if (!muted && state == _VoiceState.thinking) {
      for (var i = 0; i < 3; i++) {
        final angle = phase + i * 2 * math.pi / 3;
        canvas.drawCircle(
          center + Offset(math.cos(angle) * 72, math.sin(angle) * 72),
          2.5 + i * .35,
          Paint()
            ..color = ChatFlexColors.orange.withValues(alpha: .35 + i * .16),
        );
      }
    }
    if (!muted && state == _VoiceState.speaking) {
      for (var i = 0; i < 3; i++) {
        final height = 5 + 8 * (.5 + .5 * math.sin(motion * 2 + i * 1.3));
        final paint = Paint()
          ..color = ChatFlexColors.orange.withValues(alpha: .42)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round;
        for (final side in [-1, 1]) {
          final x = 100.0 + side * (69 + i * 8);
          canvas.drawLine(
            Offset(x, 80 - height),
            Offset(x, 80 + height),
            paint,
          );
        }
      }
    }
    final head = Path()
      ..moveTo(61, 96)
      ..cubicTo(58, 65 + movement, 72, 42, 100, 42)
      ..cubicTo(128, 42, 142, 65 - movement, 139, 96)
      ..quadraticBezierTo(138, 112, 122, 112)
      ..lineTo(78, 112)
      ..quadraticBezierTo(62, 112, 61, 96)
      ..close();
    final arms = Paint()
      ..color = ChatFlexColors.orangeStrong
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      final x = 73.0 + i * 18;
      final endX = 46.0 + i * 36 + math.sin(motion + i * .9) * 6 * strength;
      final endY =
          145.0 +
          (i == 1 || i == 2 ? 9 : 0) +
          math.cos(motion + i) * 4 * strength;
      final path = Path()
        ..moveTo(x, 104)
        ..cubicTo(x, 126, endX, 125, endX, endY);
      canvas.drawPath(path, arms);
      canvas.drawCircle(
        Offset(endX, endY),
        6,
        Paint()..color = ChatFlexColors.orangeStrong,
      );
    }
    canvas.drawPath(
      head,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFAD61), Color(0xFFF16622), Color(0xFFBD4C1E)],
        ).createShader(const Rect.fromLTWH(60, 40, 80, 75)),
    );
    final gaze = state == _VoiceState.thinking && !muted
        ? math.sin(phase) * 3
        : 0.0;
    final blink = !muted && progress > .94 && progress < .97;
    final eyes = Paint()..color = const Color(0xFF552418);
    for (final x in [86.0, 114.0]) {
      if (blink) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(x + gaze, 81), width: 7, height: 2),
            const Radius.circular(2),
          ),
          eyes,
        );
      } else {
        canvas.drawCircle(Offset(x + gaze, 81), 3.5, eyes);
      }
    }
    if (!muted && state == _VoiceState.speaking) {
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(100, 95),
          width: 6,
          height: 2 + 4 * (.5 + .5 * math.sin(motion * 2)),
        ),
        eyes,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OrbPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.state != state ||
      oldDelegate.muted != muted;
}

class _Control extends StatelessWidget {
  const _Control({
    required this.icon,
    required this.label,
    this.onPressed,
    this.color = const Color(0xFF292725),
    this.foregroundColor = Colors.white,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final Color foregroundColor;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      IconButton.filled(
        tooltip: label,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: color,
          foregroundColor: foregroundColor,
          minimumSize: const Size(50, 50),
        ),
        icon: Icon(icon),
      ),
    ],
  );
}
