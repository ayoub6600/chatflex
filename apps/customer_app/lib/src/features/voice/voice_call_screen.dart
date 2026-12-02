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
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF11100F),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'إغلاق',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: Colors.white,
                  ),
                ),
                const Expanded(
                  child: Column(
                    children: [
                      Text(
                        'ChatFlex Live',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'معاينة صوتية',
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 48),
              ],
            ),
            Expanded(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AnimatedBuilder(
                    animation: _animation,
                    builder: (context, _) => CustomPaint(
                      size: const Size(200, 200),
                      painter: _OrbPainter(_animation.value, _state, _muted),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              _muted
                  ? 'الميكروفون مكتوم'
                  : switch (_state) {
                      _VoiceState.listening => 'نسمع فيك',
                      _VoiceState.thinking => 'نفكر معاك',
                      _VoiceState.speaking => 'نتكلم معاك',
                    },
              style: const TextStyle(
                color: Colors.white,
                fontSize: 25,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'معاينة للحركة فقط · الصوت المباشر غير متصل بعد',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                for (final entry in [
                  (_VoiceState.listening, 'استماع'),
                  (_VoiceState.thinking, 'تفكير'),
                  (_VoiceState.speaking, 'كلام'),
                ])
                  ChoiceChip(
                    label: Text(entry.$2),
                    selected: _state == entry.$1,
                    onSelected: (_) => setState(() => _state = entry.$1),
                    showCheckmark: false,
                    labelStyle: TextStyle(
                      color: _state == entry.$1 ? Colors.white : Colors.white60,
                    ),
                    backgroundColor: Colors.white10,
                    selectedColor: ChatFlexColors.orangeStrong,
                    side: BorderSide.none,
                  ),
              ],
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _Control(
                  icon: _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  label: _muted ? 'إلغاء الكتم' : 'كتم',
                  onPressed: () => setState(() => _muted = !_muted),
                ),
                const SizedBox(width: 36),
                _Control(
                  icon: Icons.call_end_rounded,
                  label: 'إنهاء',
                  color: const Color(0xFFCD4A3E),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    ),
  );
}

class _OrbPainter extends CustomPainter {
  _OrbPainter(this.progress, this.state, this.muted);
  final double progress;
  final _VoiceState state;
  final bool muted;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final phase = progress * 2 * math.pi;
    final strength = muted
        ? .15
        : switch (state) {
            _VoiceState.listening => .55,
            _VoiceState.thinking => .35,
            _VoiceState.speaking => 1.0,
          };
    for (var ring = 3; ring >= 1; ring--) {
      canvas.drawCircle(
        center,
        65 + ring * 18 + math.sin(phase + ring) * 3 * strength,
        Paint()
          ..color = ChatFlexColors.orange.withValues(alpha: .025 * (4 - ring)),
      );
    }
    final path = Path();
    for (var i = 0; i <= 180; i++) {
      final angle = i * 2 * math.pi / 180;
      final radius =
          69 +
          strength *
              (5 * math.sin(angle * 3 + phase) +
                  3 * math.sin(angle * 6 - phase * 2));
      final point =
          center + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawShadow(
      path,
      ChatFlexColors.orange.withValues(alpha: .7),
      35,
      false,
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(-.35 + math.sin(phase) * .12, -.4),
          radius: 1.1,
          colors: const [
            Color(0xFFFFD79A),
            Color(0xFFFF9A46),
            Color(0xFFE55C21),
            Color(0xFF6B2515),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: 80)),
    );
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
    required this.onPressed,
    this.color = const Color(0xFF292725),
  });
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      IconButton.filled(
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          minimumSize: const Size(64, 64),
        ),
        icon: Icon(icon),
      ),
      const SizedBox(height: 8),
      Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
    ],
  );
}
