import 'dart:async';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

  /// Turns waiting for the next steps, so two quick turns both count.
  final _turns = <math.Point<int>>[];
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
        HapticFeedback.lightImpact();
        _placeFood();
      } else {
        _snake.removeLast();
      }
    });
  }

  /// Queues a turn; returns whether it counted.
  bool _turn(math.Point<int> to) {
    final last = _turns.isEmpty ? _heading : _turns.last;
    // No going the same way again, and no turning straight back into itself.
    if (to == last || (to.x == -last.x && to.y == -last.y)) return false;
    if (_turns.length >= 2) return false;
    _turns.add(to);
    return true;
  }

  /// How far the finger moved since the last turn; a turn happens as soon as
  /// it passes a few pixels, while the finger is still down.
  Offset _drag = Offset.zero;

  void _dragStart(DragStartDetails _) => _drag = Offset.zero;

  void _dragMove(DragUpdateDetails details) {
    _drag += details.delta;
    if (_drag.distance < 14) return;
    final turned = _turn(
      _drag.dx.abs() > _drag.dy.abs()
          ? math.Point(_drag.dx > 0 ? 1 : -1, 0)
          : math.Point(0, _drag.dy > 0 ? 1 : -1),
    );
    if (turned) HapticFeedback.selectionClick();
    _drag = Offset.zero;
  }

  void _turnByButton(math.Point<int> to) {
    if (_turn(to)) HapticFeedback.selectionClick();
  }

  /// A tap turns toward the side of the board that was tapped.
  void _tap(TapUpDetails details, double size) {
    final p = details.localPosition - Offset(size / 2, size / 2);
    _turn(
      p.dx.abs() > p.dy.abs()
          ? math.Point(p.dx > 0 ? 1 : -1, 0)
          : math.Point(0, p.dy > 0 ? 1 : -1),
    );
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
                // Separate vertical and horizontal drags win over the chat's
                // scrolling, so a swipe on the board steers instead of scrolling.
                return GestureDetector(
                  onVerticalDragStart: _dragStart,
                  onVerticalDragUpdate: _dragMove,
                  onHorizontalDragStart: _dragStart,
                  onHorizontalDragUpdate: _dragMove,
                  onTapUp: (details) => _tap(details, size),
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
            const SizedBox(height: 8),
            _Pad(onTurn: _turnByButton),
            const SizedBox(height: 6),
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

/// Arrow buttons under the board, laid out the same in Arabic and English.
class _Pad extends StatelessWidget {
  const _Pad({required this.onTurn});

  final ValueChanged<math.Point<int>> onTurn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget key(IconData icon, math.Point<int> to, String label) => Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: scheme.surfaceContainerHighest,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTapDown: (_) => onTurn(to),
          onTap: () {},
          child: SizedBox.square(
            dimension: 46,
            child: Icon(icon, semanticLabel: label, color: scheme.onSurface),
          ),
        ),
      ),
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          key(Icons.keyboard_arrow_up_rounded, const math.Point(0, -1), 'فوق'),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              key(
                Icons.keyboard_arrow_left_rounded,
                const math.Point(-1, 0),
                'يسار',
              ),
              const SizedBox(width: 46),
              key(
                Icons.keyboard_arrow_right_rounded,
                const math.Point(1, 0),
                'يمين',
              ),
            ],
          ),
          key(Icons.keyboard_arrow_down_rounded, const math.Point(0, 1), 'تحت'),
        ],
      ),
    );
  }
}
