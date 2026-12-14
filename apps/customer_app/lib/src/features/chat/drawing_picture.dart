import 'dart:async';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'message_bubble.dart';

/// «ارسملي صورة»: a picture the octopus is still drawing. Instead of a
/// spinner the card plays a little snake game (it plays itself; swipe to take
/// over) with a 0–100 % bar under it, then turns into the finished picture.
class DrawingPicture extends StatefulWidget {
  const DrawingPicture({super.key, required this.url, this.client});

  /// `…/api/v1/drawings/<token>`: the picture once ready; `/status` while not.
  final Uri url;

  /// Tests pass their own; the app uses a plain client (the token is the key).
  final Dio? client;

  /// Replies whose picture is drawn by the octopus rather than found.
  static bool isDrawing(Uri url) => url.path.contains('/api/v1/drawings/');

  /// Estimated progress for a drawing that started [elapsed] ago: quick at
  /// first, slowing down, never past 95 % until the picture is really there.
  static double estimate(Duration elapsed) {
    final seconds = elapsed.inMilliseconds / 1000;
    return math.min(.95, 1 - math.exp(-seconds / 9));
  }

  @override
  State<DrawingPicture> createState() => _DrawingPictureState();
}

enum _Stage { drawing, ready, failed }

class _DrawingPictureState extends State<DrawingPicture> {
  late final Dio _dio =
      widget.client ??
      Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
  final _watch = Stopwatch()..start();
  Duration _serverElapsed = Duration.zero;
  Timer? _poll;
  Timer? _tick;
  _Stage _stage = _Stage.drawing;
  double _shown = 0;
  int _misses = 0;

  @override
  void initState() {
    super.initState();
    _check();
    _poll = Timer.periodic(const Duration(milliseconds: 1500), (_) => _check());
    _tick = Timer.periodic(const Duration(milliseconds: 120), (_) {
      if (!mounted || _stage != _Stage.drawing) return;
      final target = DrawingPicture.estimate(_watch.elapsed + _serverElapsed);
      setState(() => _shown = math.max(_shown, target));
    });
  }

  Future<void> _check() async {
    try {
      final response = await _dio.getUri<Map<String, dynamic>>(
        widget.url.replace(path: '${widget.url.path}/status'),
      );
      final data = response.data?['data'] as Map<String, dynamic>? ?? const {};
      final status = data['status'] as String? ?? 'pending';
      final elapsed = (data['elapsed_ms'] as num?)?.toInt() ?? 0;
      if (!mounted) return;
      if (status == 'ready') {
        _finish(_Stage.ready);
      } else if (status == 'failed' || status == 'missing') {
        _finish(_Stage.failed);
      } else if (_serverElapsed == Duration.zero && elapsed > 0) {
        // Reopened later: carry on from where the drawing really is.
        _serverElapsed = Duration(milliseconds: elapsed);
        _watch.reset();
      }
    } catch (_) {
      // A dropped request is not a failed drawing; give up after ~2 minutes.
      if (++_misses > 80 && mounted) _finish(_Stage.failed);
    }
  }

  void _finish(_Stage stage) {
    _poll?.cancel();
    _tick?.cancel();
    setState(() {
      _stage = stage;
      if (stage == _Stage.ready) _shown = 1;
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    if (_stage == _Stage.ready) {
      return ShownPicture(title: '', url: widget.url);
    }
    final scheme = Theme.of(context).colorScheme;
    if (_stage == _Stage.failed) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(
          arabic
              ? 'ما قدرتش نكمّل الرسمة 😔 جرّب تطلبها مرة ثانية.'
              : "I couldn't finish this drawing 😔 Please ask again.",
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      );
    }
    final percent = (_shown * 100).floor().clamp(0, 100);
    return Padding(
      key: const ValueKey('drawing-picture'),
      padding: const EdgeInsets.only(top: 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: const AspectRatio(aspectRatio: 4 / 3, child: SnakeGame()),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    arabic
                        ? 'الأخطبوط يرسم… العب شوية 🐍'
                        : 'The octopus is drawing… play a bit 🐍',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  '$percent%',
                  key: const ValueKey('drawing-percent'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: _shown),
                duration: const Duration(milliseconds: 300),
                builder: (context, value, _) => LinearProgressIndicator(
                  value: value,
                  minHeight: 7,
                  color: ChatFlexColors.orange,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small snake game. It steers itself toward the food; a swipe takes over
/// for a few seconds, then it goes back to playing on its own.
class SnakeGame extends StatefulWidget {
  const SnakeGame({super.key, this.columns = 16, this.rows = 12});

  final int columns;
  final int rows;

  @override
  State<SnakeGame> createState() => _SnakeGameState();
}

class _SnakeGameState extends State<SnakeGame> {
  final _random = math.Random();
  late List<math.Point<int>> _snake;
  late math.Point<int> _food;
  math.Point<int> _heading = const math.Point(1, 0);
  DateTime _manualUntil = DateTime.fromMillisecondsSinceEpoch(0);
  int _score = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _reset();
    _timer = Timer.periodic(const Duration(milliseconds: 140), (_) => _step());
  }

  void _reset() {
    final y = widget.rows ~/ 2;
    _snake = [for (var x = 4; x >= 2; x--) math.Point(x, y)];
    _heading = const math.Point(1, 0);
    _score = 0;
    _placeFood();
  }

  void _placeFood() {
    final free = [
      for (var x = 0; x < widget.columns; x++)
        for (var y = 0; y < widget.rows; y++)
          if (!_snake.contains(math.Point(x, y))) math.Point(x, y),
    ];
    _food = free.isEmpty ? _snake.last : free[_random.nextInt(free.length)];
  }

  bool _safe(math.Point<int> cell) =>
      cell.x >= 0 &&
      cell.y >= 0 &&
      cell.x < widget.columns &&
      cell.y < widget.rows &&
      !_snake.sublist(0, _snake.length - 1).contains(cell);

  /// Greedy autopilot: the safe move that gets closest to the food.
  math.Point<int> _autopilot() {
    const moves = [
      math.Point(1, 0),
      math.Point(-1, 0),
      math.Point(0, 1),
      math.Point(0, -1),
    ];
    final head = _snake.first;
    math.Point<int>? best;
    var bestScore = double.infinity;
    for (final move in moves) {
      if (move.x == -_heading.x && move.y == -_heading.y) continue;
      final next = head + move;
      if (!_safe(next)) continue;
      final exits = moves.where((m) => _safe(next + m)).length;
      final score =
          ((next.x - _food.x).abs() + (next.y - _food.y).abs()) +
          (exits == 0 ? 1000 : 0) +
          _random.nextDouble() * .3;
      if (score < bestScore) {
        bestScore = score;
        best = move;
      }
    }
    return best ?? _heading;
  }

  void _step() {
    if (!mounted) return;
    setState(() {
      if (DateTime.now().isAfter(_manualUntil)) _heading = _autopilot();
      final next = _snake.first + _heading;
      if (!_safe(next)) {
        _reset();
        return;
      }
      _snake.insert(0, next);
      if (next == _food) {
        _score++;
        _placeFood();
      } else {
        _snake.removeLast();
      }
    });
  }

  void _swipe(DragEndDetails details) {
    final v = details.velocity.pixelsPerSecond;
    if (v.distance < 80) return;
    final move = v.dx.abs() > v.dy.abs()
        ? math.Point(v.dx > 0 ? 1 : -1, 0)
        : math.Point(0, v.dy > 0 ? 1 : -1);
    if (move.x == -_heading.x && move.y == -_heading.y) return;
    _heading = move;
    _manualUntil = DateTime.now().add(const Duration(seconds: 4));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onPanEnd: _swipe,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _SnakePainter(
                snake: List.of(_snake),
                food: _food,
                columns: widget.columns,
                rows: widget.rows,
              ),
            ),
          ),
          Positioned(
            top: 8,
            right: 10,
            child: Text(
              '🍊 $_score',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SnakePainter extends CustomPainter {
  _SnakePainter({
    required this.snake,
    required this.food,
    required this.columns,
    required this.rows,
  });

  final List<math.Point<int>> snake;
  final math.Point<int> food;
  final int columns;
  final int rows;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = math.min(size.width / columns, size.height / rows);
    final origin = Offset(
      (size.width - cell * columns) / 2,
      (size.height - cell * rows) / 2,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B1530), Color(0xFF0F1B2B)],
        ).createShader(Offset.zero & size),
    );
    final dot = Paint()..color = Colors.white.withValues(alpha: .05);
    for (var x = 0; x < columns; x++) {
      for (var y = 0; y < rows; y++) {
        canvas.drawCircle(
          origin + Offset((x + .5) * cell, (y + .5) * cell),
          1.2,
          dot,
        );
      }
    }
    Rect rect(math.Point<int> p, double inset) => Rect.fromLTWH(
      origin.dx + p.x * cell + inset,
      origin.dy + p.y * cell + inset,
      cell - inset * 2,
      cell - inset * 2,
    );
    canvas.drawCircle(
      rect(food, 0).center,
      cell * .34,
      Paint()..color = ChatFlexColors.orange,
    );
    for (var i = snake.length - 1; i >= 0; i--) {
      final t = snake.length == 1 ? 1.0 : 1 - i / (snake.length - 1);
      final color = Color.lerp(
        const Color(0xFF6C4BD8),
        const Color(0xFF3FD0C9),
        t,
      )!;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect(snake[i], cell * .08),
          Radius.circular(cell * .3),
        ),
        Paint()..color = color,
      );
    }
    if (snake.isNotEmpty) {
      final head = rect(snake.first, 0).center;
      final eye = Paint()..color = Colors.white;
      canvas.drawCircle(
        head + Offset(-cell * .15, -cell * .12),
        cell * .09,
        eye,
      );
      canvas.drawCircle(
        head + Offset(cell * .15, -cell * .12),
        cell * .09,
        eye,
      );
    }
  }

  @override
  bool shouldRepaint(_SnakePainter old) => true;
}
