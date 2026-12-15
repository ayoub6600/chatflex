import 'dart:async';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'pictures.dart';

/// «اصنع لي صورة»: while the server draws the picture, the customer plays a
/// small snake game, with how far along the drawing is (0–100) under it.
///
/// The server does not report its progress, so the number is an estimate
/// from the usual drawing time that slows down near the end and jumps to 100
/// when the picture arrives.
class DrawingCard extends StatefulWidget {
  const DrawingCard({
    super.key,
    required this.draw,
    required this.onDone,
    this.board,
    this.file = false,
  });

  /// A file (PDF, PowerPoint, a page…) instead of a picture: takes longer.
  final bool file;

  /// Asks the server for the picture; returns the reply's new content.
  final Future<String> Function() draw;
  final ValueChanged<String> onDone;

  /// This week's snake board; with a score, saves it first.
  final Future<Map<String, dynamic>> Function({int? score})? board;

  @override
  State<DrawingCard> createState() => _DrawingCardState();
}

class _DrawingCardState extends State<DrawingCard> {
  static const _cells = 14;

  final _random = math.Random();
  final _clock = Stopwatch()..start();
  Timer? _tick;
  List<math.Point<int>> _snake = [];
  math.Point<int> _heading = const math.Point(1, 0);

  /// Turns not yet taken, in order: two quick swipes inside one step both count.
  final List<math.Point<int>> _turns = [];
  late math.Point<int> _food;
  int _score = 0;
  int _best = 0;
  double _percent = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _restart();
    _tick = Timer.periodic(const Duration(milliseconds: 160), (_) => _step());
    unawaited(_run());
  }

  Future<void> _run() async {
    setState(() => _failed = false);
    try {
      final content = await widget.draw();
      if (!mounted) return;
      _save(math.max(_best, _score));
      setState(() => _percent = 100);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (mounted) widget.onDone(content);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _restart() {
    _snake = [
      const math.Point(5, 7),
      const math.Point(4, 7),
      const math.Point(3, 7),
    ];
    _heading = const math.Point(1, 0);
    _turns.clear();
    _score = 0;
    _placeFood();
  }

  int _saved = 0;

  /// A new best of this round goes on the weekly board.
  void _save(int score) {
    if (score <= _saved || widget.board == null) return;
    _saved = score;
    unawaited(
      widget.board!(score: score).catchError((_) => <String, dynamic>{}),
    );
  }

  void _placeFood() {
    do {
      _food = math.Point(_random.nextInt(_cells), _random.nextInt(_cells));
    } while (_snake.contains(_food));
  }

  void _step() {
    if (!mounted) return;
    final seconds = _clock.elapsedMilliseconds / 1000;
    setState(() {
      if (_percent < 100) {
        _percent =
            95 * (1 - math.exp(-seconds / ((widget.file ? 45.0 : 20.0) / 2.2)));
      }
      if (_turns.isNotEmpty) _heading = _turns.removeAt(0);
      final head = _snake.first;
      final next = math.Point(
        (head.x + _heading.x) % _cells,
        (head.y + _heading.y) % _cells,
      );
      if (_snake.contains(next)) {
        _save(_score);
        _best = math.max(_best, _score);
        _restart();
        return;
      }
      _snake = [next, ..._snake];
      if (next == _food) {
        _score++;
        _placeFood();
      } else {
        _snake.removeLast();
      }
    });
  }

  void _turn(math.Point<int> to) {
    final last = _turns.isEmpty ? _heading : _turns.last;
    // Same way again, or straight back into itself: nothing to do.
    if (to == last || (to.x == -last.x && to.y == -last.y)) return;
    if (_turns.length < 2) _turns.add(to);
  }

  static math.Point<int> _way(Offset d) => d.dx.abs() > d.dy.abs()
      ? math.Point(d.dx > 0 ? 1 : -1, 0)
      : math.Point(0, d.dy > 0 ? 1 : -1);

  /// Where the finger was when it last turned the snake.
  Offset? _anchor;
  Offset? _down;
  bool _moved = false;

  void _dragStart(DragStartDetails details) {
    _anchor = _down = details.localPosition;
    _moved = false;
  }

  /// Turns as soon as the finger has moved a little, without waiting for it to
  /// lift: the customer can steer in one long drag, slowly or fast.
  void _dragUpdate(DragUpdateDetails details) {
    final anchor = _anchor ??= details.localPosition;
    final d = details.localPosition - anchor;
    if (d.distance < 14) return;
    _moved = true;
    _turn(_way(d));
    _anchor = details.localPosition;
  }

  /// A tap (no real drag) turns toward the side of the board that was tapped.
  void _dragEnd(double size) {
    final down = _down;
    if (!_moved && down != null) {
      _turn(_way(down - Offset(size / 2, size / 2)));
    }
    _anchor = _down = null;
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = _percent.floor().clamp(0, 100);
    return Padding(
      key: const ValueKey('drawing-card'),
      padding: const EdgeInsets.only(top: 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.maxWidth;
                // The board keeps the finger: the chat list must not scroll while playing.
                return RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  gestures: {
                    _BoardDrag:
                        GestureRecognizerFactoryWithHandlers<_BoardDrag>(
                          _BoardDrag.new,
                          (drag) => drag
                            ..dragStartBehavior = DragStartBehavior.down
                            ..onStart = _dragStart
                            ..onUpdate = _dragUpdate
                            ..onEnd = ((_) => _dragEnd(size))
                            ..onCancel = (() => _dragEnd(size)),
                        ),
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: SizedBox.square(
                      dimension: size,
                      child: CustomPaint(
                        painter: _BoardPainter(
                          cells: _cells,
                          snake: _snake,
                          food: _food,
                          background: scheme.surfaceContainerHighest,
                          grid: Colors.white.withValues(alpha: .04),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _failed
                        ? 'ما قدرتش نوصل للسيرفر'
                        : widget.file
                        ? 'قاعد نجهّز الملف… العب الدودة لين نكمّل 🐍'
                        : 'قاعد نرسم… العب الدودة لين نكمّل 🐍',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                Text(
                  '🍎 $_score${_best > 0 ? ' · $_best' : ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (widget.board != null)
                  IconButton(
                    key: const ValueKey('snake-board'),
                    tooltip: 'أبطال الدودة',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      _save(math.max(_best, _score));
                      showSnakeBoard(context, widget.board!());
                    },
                    icon: const Text('🏆', style: TextStyle(fontSize: 18)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (_failed)
              TextButton(onPressed: _run, child: const Text('جرّب مرة ثانية'))
            else
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: _percent / 100,
                        minHeight: 8,
                        color: ChatFlexColors.orange,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 44,
                    child: Text(
                      '$shown%',
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// A drag that claims the finger at once, before the chat list can take it.
class _BoardDrag extends PanGestureRecognizer {
  _BoardDrag();

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }

  @override
  String get debugDescription => 'snake board drag';
}

class _BoardPainter extends CustomPainter {
  _BoardPainter({
    required this.cells,
    required this.snake,
    required this.food,
    required this.background,
    required this.grid,
  });

  final int cells;
  final List<math.Point<int>> snake;
  final math.Point<int> food;
  final Color background;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / cells;
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final line = Paint()..color = grid;
    for (var i = 1; i < cells; i++) {
      canvas.drawLine(Offset(i * cell, 0), Offset(i * cell, size.height), line);
      canvas.drawLine(Offset(0, i * cell), Offset(size.width, i * cell), line);
    }
    canvas.drawCircle(
      Offset((food.x + .5) * cell, (food.y + .5) * cell),
      cell * .36,
      Paint()..color = const Color(0xFFE5484D),
    );
    for (var i = snake.length - 1; i >= 0; i--) {
      final part = snake[i];
      final fade = 1 - (i / math.max(snake.length, 1)) * .55;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(part.x * cell, part.y * cell, cell, cell).deflate(1.5),
          Radius.circular(cell * (i == 0 ? .45 : .3)),
        ),
        Paint()..color = ChatFlexColors.orange.withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(_BoardPainter oldDelegate) => true;
}
