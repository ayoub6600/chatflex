import 'package:flutter/material.dart';

import 'chatflex_theme.dart';

/// The ChatFlex octopus app icon, for logos and the assistant's avatar.
class ChatFlexMark extends StatelessWidget {
  const ChatFlexMark({
    super.key,
    this.size = 40,
    this.backgroundColor,
    this.foregroundColor = ChatFlexColors.orange,
  });

  final double size;

  /// Kept for older callers; the icon artwork has its own colors.
  final Color? backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'ChatFlex',
    image: true,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(size * .26),
      child: Image.asset(
        'assets/brand_octopus.png',
        package: 'design_system',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (context, _, _) => SizedBox(width: size, height: size),
      ),
    ),
  );
}
