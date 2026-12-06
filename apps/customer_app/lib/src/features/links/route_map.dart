import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// A point on the map, in degrees.
typedef MapPoint = ({double lat, double lng});

/// Web-Mercator pixel position of [p] at [zoom] (256 px tiles).
Offset mercator(MapPoint p, int zoom) {
  final scale = 256.0 * (1 << zoom);
  final lat = p.lat.clamp(-85.0, 85.0) * math.pi / 180;
  final x = (p.lng + 180) / 360 * scale;
  final y =
      (1 - math.log(math.tan(lat) + 1 / math.cos(lat)) / math.pi) / 2 * scale;
  return Offset(x, y);
}

/// The closest zoom (≤ 16) where every point fits inside [size] minus a
/// margin for the pins.
int fitZoom(List<MapPoint> points, Size size, {double margin = 36}) {
  if (points.length < 2) return 15;
  for (var zoom = 16; zoom > 3; zoom--) {
    final px = points.map((p) => mercator(p, zoom)).toList();
    final width =
        px.map((o) => o.dx).reduce(math.max) -
        px.map((o) => o.dx).reduce(math.min);
    final height =
        px.map((o) => o.dy).reduce(math.max) -
        px.map((o) => o.dy).reduce(math.min);
    if (width <= size.width - margin * 2 &&
        height <= size.height - margin * 2) {
      return zoom;
    }
  }
  return 3;
}

/// A small from→to map from OpenStreetMap tiles, with no map SDK: enough
/// for the person to see where the taxi goes before tapping «تأكيد».
class RouteMap extends StatelessWidget {
  const RouteMap({super.key, required this.from, this.to, this.height = 150});

  final MapPoint from;
  final MapPoint? to;
  final double height;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, height);
        final points = [from, ?to];
        final zoom = fitZoom(points, size);
        final px = points.map((p) => mercator(p, zoom)).toList();
        final center = Offset(
          (px.map((o) => o.dx).reduce(math.max) +
                  px.map((o) => o.dx).reduce(math.min)) /
              2,
          (px.map((o) => o.dy).reduce(math.max) +
                  px.map((o) => o.dy).reduce(math.min)) /
              2,
        );
        final origin = center - Offset(size.width / 2, size.height / 2);
        final tiles = 1 << zoom;
        final firstX = (origin.dx / 256).floor();
        final firstY = (origin.dy / 256).floor();
        final lastX = ((origin.dx + size.width) / 256).floor();
        final lastY = ((origin.dy + size.height) / 256).floor();
        final local = px.map((o) => o - origin).toList();
        return ClipRRect(
          key: const ValueKey('route-map'),
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: Stack(
              children: [
                const Positioned.fill(
                  child: ColoredBox(color: Color(0xFFE8E4DC)),
                ),
                for (var x = firstX; x <= lastX; x++)
                  for (var y = firstY; y <= lastY; y++)
                    if (y >= 0 && y < tiles)
                      Positioned(
                        left: x * 256 - origin.dx,
                        top: y * 256 - origin.dy,
                        width: 256,
                        height: 256,
                        child: Image.network(
                          'https://tile.openstreetmap.org/$zoom/${x % tiles}/$y.png',
                          headers: const {
                            'User-Agent': 'ChatFlex/1.0 (+https://chatflex.aljidartech.com)',
                          },
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                Positioned.fill(
                  child: CustomPaint(painter: _RoutePainter(local)),
                ),
                const PositionedDirectional(
                  end: 6,
                  bottom: 4,
                  child: Text(
                    '© OpenStreetMap',
                    style: TextStyle(fontSize: 9, color: Colors.black54),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.points);

  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length > 1) {
      canvas.drawLine(
        points.first,
        points.last,
        Paint()
          ..color = ChatFlexColors.orange
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      );
    }
    for (var i = 0; i < points.length; i++) {
      final color = i == 0 ? const Color(0xFF1E9E5A) : ChatFlexColors.orange;
      canvas.drawCircle(points[i], 9, Paint()..color = Colors.white);
      canvas.drawCircle(points[i], 6, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_RoutePainter old) => old.points != points;
}
