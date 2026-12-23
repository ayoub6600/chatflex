import 'dart:async';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// The customer's octopus in a round bubble that floats at the top of the
/// chat, always there: it listens while they type, thinks while the reply is
/// prepared, talks while it is written, and shows how it feels about the
/// answer (laughs, cares, cheers) with a little emoji pop. Drag it anywhere;
/// it settles on the nearest side. Tap for options.
class FloatingOctopus extends StatefulWidget {
  const FloatingOctopus({
    super.key,
    required this.look,
    required this.mood,
    required this.feeling,
    required this.top,
    required this.onTap,
    this.reactionKey = 0,
    this.emoji,
    this.docked = false,
  });

  /// Sits still in the middle of the top bar (like a profile picture)
  /// instead of floating over the chat.
  final bool docked;

  final OctopusLook look;
  final OctopusMood mood;
  final OctopusFeeling feeling;

  /// The highest it may sit (below the top bar).
  final double top;
  final VoidCallback onTap;

  /// Changes when a new reply arrives: the octopus hops and shows [emoji].
  final int reactionKey;
  final String? emoji;

  static const size = 64.0;

  @override
  State<FloatingOctopus> createState() => _FloatingOctopusState();
}

class _FloatingOctopusState extends State<FloatingOctopus>
    with TickerProviderStateMixin {
  /// Where it rests: x from 0 (start side) to 1 (end side), y below [top].
  Offset? _spot;
  Offset? _drag;
  late final _hop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final _float = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );
  String? _shownEmoji;
  Timer? _emojiTimer;

  /// Mouth movement while it «talks» the reply being written.
  double _talk() {
    final t = DateTime.now().millisecondsSinceEpoch / 1000;
    return (.35 + .3 * math.sin(t * 13) + .2 * math.sin(t * 7.3)).clamp(0, 1);
  }

  @override
  void initState() {
    super.initState();
    if (OctopusCharacter.animate) _float.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(FloatingOctopus old) {
    super.didUpdateWidget(old);
    if (widget.reactionKey != old.reactionKey) {
      if (OctopusCharacter.animate) _hop.forward(from: 0);
      _emojiTimer?.cancel();
      setState(() => _shownEmoji = widget.emoji);
      _emojiTimer = Timer(const Duration(milliseconds: 2600), () {
        if (mounted) setState(() => _shownEmoji = null);
      });
    }
  }

  @override
  void dispose() {
    _hop.dispose();
    _float.dispose();
    _emojiTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.docked) {
      return GestureDetector(onTap: widget.onTap, child: _bubble(context));
    }
    const size = FloatingOctopus.size;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, box) {
        final maxX = box.maxWidth - size - 12;
        final maxY = math.max(widget.top + 8, box.maxHeight * .55);
        // Starts on the end side, just under the top bar (Muse-style).
        final rest = _spot ?? Offset(rtl ? 0 : 1, widget.top + 10);
        final x = _drag?.dx ?? 12 + rest.dx * (maxX - 12);
        final y = (_drag?.dy ?? rest.dy).clamp(widget.top + 4, maxY);
        return Stack(
          children: [
            AnimatedPositioned(
              duration: _drag == null
                  ? const Duration(milliseconds: 380)
                  : Duration.zero,
              curve: Curves.easeOutBack,
              left: x,
              top: y,
              child: GestureDetector(
                onPanStart: (d) => setState(() => _drag = Offset(x, y)),
                onPanUpdate: (d) => setState(() {
                  final at = (_drag ?? Offset(x, y)) + d.delta;
                  _drag = Offset(at.dx.clamp(0, maxX + 12), at.dy);
                }),
                onPanEnd: (_) => setState(() {
                  final at = _drag ?? Offset(x, y);
                  _spot = Offset(
                    at.dx + size / 2 < box.maxWidth / 2 ? 0 : 1,
                    at.dy.clamp(widget.top + 4, maxY),
                  );
                  _drag = null;
                }),
                onTap: widget.onTap,
                child: _bubble(context),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _bubble(BuildContext context) {
    final docked = widget.docked;
    final size = docked ? 42.0 : FloatingOctopus.size;
    final name = widget.look.name.isEmpty ? 'ChatFlex' : widget.look.name;
    final glow = switch (widget.mood) {
      OctopusMood.thinking => const Color(0xFF8E7CFF),
      OctopusMood.speaking => ChatFlexColors.orange,
      OctopusMood.listening => const Color(0xFF3DDC97),
      _ => widget.look.colors.middle,
    };
    return Semantics(
      button: true,
      label: name,
      child: AnimatedBuilder(
        animation: Listenable.merge([_hop, _float]),
        builder: (context, child) {
          final hop = math.sin(_hop.value * math.pi) * (1 - _hop.value);
          final float = (_float.value - .5) * (docked ? 2 : 6);
          return Transform.translate(
            offset: Offset(0, float - (docked ? 6 : 22) * hop),
            child: Transform.scale(scale: 1 + .12 * hop, child: child),
          );
        },
        child: SizedBox(
          width: size + (docked ? 14 : 30),
          height: size + (docked ? 10 : 30),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      Colors.white.withValues(alpha: .95),
                      widget.look.colors.light.withValues(alpha: .75),
                    ],
                  ),
                  border: Border.all(color: glow, width: docked ? 2 : 2.5),
                  boxShadow: [
                    BoxShadow(
                      color: glow.withValues(
                        alpha: widget.mood == OctopusMood.idle ? .25 : .55,
                      ),
                      blurRadius: widget.mood == OctopusMood.idle ? 10 : 18,
                      spreadRadius: widget.mood == OctopusMood.idle ? 0 : 2,
                    ),
                  ],
                ),
                child: ClipOval(
                  // A bust like a profile picture: the head fills the
                  // circle and the arms wave at the bottom edge.
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    maxWidth: size * 1.3,
                    maxHeight: size * 1.6,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: ExcludeSemantics(
                        child: OctopusCharacter(
                          key: const ValueKey('floating-octopus-character'),
                          mood: widget.mood,
                          feeling: widget.feeling,
                          mouth: widget.mood == OctopusMood.speaking
                              ? _talk
                              : null,
                          size: size * 1.12,
                          look: widget.look,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.mood == OctopusMood.thinking)
                const Positioned(top: 0, right: 2, child: _ThinkingDots()),
              Positioned(
                top: docked ? -4 : -6,
                left: docked ? -12 : 0,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  transitionBuilder: (child, a) =>
                      ScaleTransition(scale: a, child: child),
                  child: _shownEmoji == null
                      ? const SizedBox.shrink()
                      : Container(
                          key: ValueKey('${_shownEmoji!}${widget.reactionKey}'),
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            shape: BoxShape.circle,
                            boxShadow: const [
                              BoxShadow(color: Colors.black26, blurRadius: 6),
                            ],
                          ),
                          child: Text(
                            _shownEmoji!,
                            style: const TextStyle(fontSize: 16),
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThinkingDots extends StatefulWidget {
  const _ThinkingDots();

  @override
  State<_ThinkingDots> createState() => _ThinkingDotsState();
}

class _ThinkingDotsState extends State<_ThinkingDots>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void initState() {
    super.initState();
    if (OctopusCharacter.animate) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(10),
      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
    ),
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF8E7CFF).withValues(
                  alpha:
                      .35 +
                      .65 *
                          (math.sin((_c.value - i * .2) * 2 * math.pi) * .5 +
                              .5),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
