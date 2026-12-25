import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'chatflex_theme.dart';

/// Frosted glass: blurs whatever is behind it, with a soft light edge and a
/// gentle top highlight, in the spirit of the iOS glass material.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding,
    this.blur = 22,
    this.tint,
    this.shadow = true,
    this.bottomEdgeOnly = false,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blur;

  /// A colour washed into the glass, such as the brand orange for a button.
  final Color? tint;
  final bool shadow;

  /// Only a hairline at the bottom, for a bar that spans the screen.
  final bool bottomEdgeOnly;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = tint ?? Colors.white;
    final top = tint != null
        ? tint!.withValues(alpha: dark ? .34 : .30)
        : base.withValues(alpha: dark ? .11 : .72);
    final bottom = tint != null
        ? tint!.withValues(alpha: dark ? .20 : .18)
        : base.withValues(alpha: dark ? .05 : .48);
    final edge = dark
        ? Colors.white.withValues(alpha: .16)
        : Colors.white.withValues(alpha: .85);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .28 : .08),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [top, bottom],
              ),
              border: bottomEdgeOnly
                  ? Border(bottom: BorderSide(color: edge, width: .5))
                  : Border.all(color: edge, width: .8),
            ),
            child: padding == null
                ? child
                : Padding(padding: padding!, child: child),
          ),
        ),
      ),
    );
  }
}

/// Soft warm light behind glass screens, so the frosted panels have
/// something to catch.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = Theme.of(context).colorScheme.surface;
    Widget orb(Alignment at, double size, Color color, double alpha) => Align(
      alignment: at,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                color.withValues(alpha: alpha),
                color.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
    return Positioned.fill(
      child: ExcludeSemantics(
        child: ColoredBox(
          color: surface,
          child: LayoutBuilder(
            builder: (context, box) {
              final big = box.biggest.shortestSide.isFinite
                  ? box.biggest.shortestSide
                  : 400.0;
              return Stack(
                children: [
                  orb(
                    const Alignment(-1.1, -.95),
                    big * 1.1,
                    ChatFlexColors.orange,
                    dark ? .22 : .20,
                  ),
                  orb(
                    const Alignment(1.2, .15),
                    big * .95,
                    ChatFlexColors.amber,
                    dark ? .12 : .18,
                  ),
                  orb(
                    const Alignment(-.6, 1.15),
                    big * .9,
                    dark ? const Color(0xFF7A3B1E) : ChatFlexColors.warmSand,
                    dark ? .30 : .55,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A bottom sheet body made of glass. Open the sheet with
/// `backgroundColor: Colors.transparent` so the blur shows through.
class GlassSheet extends StatelessWidget {
  const GlassSheet({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surface.withValues(alpha: .80),
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: .16)),
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            // The drag handle sits above the glass, so the title needs its
            // own room or its letters touch the rounded edge.
            child: Padding(
              padding: const EdgeInsets.only(top: 18),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
