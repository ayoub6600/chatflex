import 'package:flutter/material.dart';

import 'chatflex_theme.dart';

/// Code-native placeholder for the selected octopus/neural hub direction.
/// The final production mark will be exported as vector artwork.
class ChatFlexMark extends StatelessWidget {
  const ChatFlexMark({
    super.key,
    this.size = 40,
    this.backgroundColor,
    this.foregroundColor = ChatFlexColors.orange,
  });

  final double size;
  final Color? backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final background =
        backgroundColor ?? Theme.of(context).colorScheme.onSurface;

    return Semantics(
      label: 'ChatFlex',
      image: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(size * .32),
        ),
        child: CustomPaint(painter: _ChatFlexMarkPainter(foregroundColor)),
      ),
    );
  }
}

class _ChatFlexMarkPainter extends CustomPainter {
  const _ChatFlexMarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..strokeCap = StrokeCap.round;
    final scale = size.width / 40;

    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(12 * scale, 7 * scale, 16 * scale, 13 * scale),
        topLeft: Radius.circular(9 * scale),
        topRight: Radius.circular(9 * scale),
        bottomLeft: Radius.circular(4 * scale),
        bottomRight: Radius.circular(4 * scale),
      ),
      paint,
    );

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5 * scale
      ..strokeCap = StrokeCap.round;
    for (final offset in const [-8.0, 0.0, 8.0]) {
      final path = Path()
        ..moveTo(20 * scale, 18 * scale)
        ..quadraticBezierTo(
          (20 + offset * .55) * scale,
          24 * scale,
          (20 + offset) * scale,
          29 * scale,
        );
      canvas.drawPath(path, stroke);
      canvas.drawCircle(
        Offset((20 + offset) * scale, 30.5 * scale),
        2.5 * scale,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ChatFlexMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}
