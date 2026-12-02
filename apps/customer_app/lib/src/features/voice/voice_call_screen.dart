import 'dart:math' as math;
import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'voice_session.dart';

enum _VoiceState { listening, thinking, speaking }

class VoiceCallScreen extends StatefulWidget {
  const VoiceCallScreen({super.key, required this.session});
  final VoiceSession session;
  @override
  State<VoiceCallScreen> createState() => _VoiceCallScreenState();
}

class _VoiceCallScreenState extends State<VoiceCallScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _animation;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.session.addListener(_refresh);
    _animation = AnimationController(
      vsync: this,
      duration: Duration(seconds: 5),
    )..repeat();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.session.removeListener(_refresh);
    unawaited(widget.session.close());
    _animation.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final session = widget.session;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        (state == AppLifecycleState.inactive &&
            [
              VoicePhase.listening,
              VoicePhase.speaking,
            ].contains(session.phase))) {
      unawaited(session.interrupt());
    }
  }

  Widget _livePanel(BuildContext context, VoiceSession session) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final status = switch (session.phase) {
      VoicePhase.ready => l10n.voiceReady,
      VoicePhase.starting => l10n.voiceStarting,
      VoicePhase.listening => l10n.listeningStatus,
      VoicePhase.reviewing => l10n.voiceReview,
      VoicePhase.thinking => l10n.thinkingStatus,
      VoicePhase.speaking => l10n.speakingStatus,
      VoicePhase.failed => switch (session.problem) {
        VoiceProblem.permission => l10n.voicePermissionError,
        VoiceProblem.language => l10n.voiceLanguageError,
        VoiceProblem.delivery => l10n.voiceDeliveryError,
        VoiceProblem.playback => l10n.voicePlaybackError,
        _ => l10n.voiceRecognitionError,
      },
      VoicePhase.closed => l10n.close,
    };
    final active = [
      VoicePhase.listening,
      VoicePhase.thinking,
      VoicePhase.speaking,
    ].contains(session.phase);
    final painterState = switch (session.phase) {
      VoicePhase.thinking => _VoiceState.thinking,
      VoicePhase.speaking => _VoiceState.speaking,
      _ => _VoiceState.listening,
    };
    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              scheme.surface.withValues(alpha: .72),
              scheme.surface.withValues(alpha: .95),
              ChatFlexColors.orange.withValues(alpha: .18),
            ],
          ),
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
          border: Border.all(
            color: ChatFlexColors.orange.withValues(alpha: .18),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 84,
                  height: 84,
                  child: Semantics(
                    label: l10n.octopusSemantics(status),
                    image: true,
                    child: AnimatedBuilder(
                      animation: _animation,
                      builder: (context, _) => CustomPaint(
                        painter: _OrbPainter(
                          MediaQuery.disableAnimationsOf(context)
                              ? 0
                              : _animation.value,
                          painterState,
                          !active,
                          session.level,
                        ),
                      ),
                    ),
                  ),
                ),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    status,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  l10n.voiceDeviceMode,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (session.transcript.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      session.transcript,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (session.reply.isNotEmpty)
                  Text(
                    session.reply,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                SizedBox(height: 8),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    _Control(
                      icon: session.phase == VoicePhase.listening
                          ? Icons.stop_rounded
                          : Icons.mic_rounded,
                      label: session.phase == VoicePhase.listening
                          ? l10n.voiceFinish
                          : l10n.voiceStart,
                      color: ChatFlexColors.orangeStrong,
                      foregroundColor: Colors.white,
                      onPressed: session.phase == VoicePhase.listening
                          ? session.finishListening
                          : session.canStart
                          ? () => session.start(
                              Localizations.localeOf(context).languageCode,
                            )
                          : null,
                    ),
                    if (session.phase == VoicePhase.reviewing &&
                        session.transcript.trim().isNotEmpty)
                      _Control(
                        icon: Icons.arrow_upward_rounded,
                        label: l10n.send,
                        color: scheme.surfaceContainerHighest,
                        foregroundColor: scheme.onSurface,
                        onPressed: session.submitReviewed,
                      ),
                    if ([
                      VoicePhase.listening,
                      VoicePhase.speaking,
                    ].contains(session.phase))
                      _Control(
                        icon: Icons.volume_off_rounded,
                        label: l10n.voiceInterrupt,
                        color: scheme.surfaceContainerHighest,
                        foregroundColor: scheme.onSurface,
                        onPressed: session.interrupt,
                      ),
                    _Control(
                      icon: Icons.close_rounded,
                      label: l10n.close,
                      color: scheme.onSurface,
                      foregroundColor: scheme.surface,
                      onPressed: () async {
                        await session.close();
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                  ],
                ),
                SizedBox(height: 8),
                Text(
                  l10n.voiceDevicePrivacy,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _livePanel(context, widget.session);
}

class _OrbPainter extends CustomPainter {
  _OrbPainter(this.progress, this.state, this.muted, [this.level = .5]);
  final double progress;
  final _VoiceState state;
  final bool muted;
  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 200, size.height / 200);
    const center = Offset(100, 100);
    final phase = progress * 2 * math.pi;
    final strength = muted
        ? .15
        : switch (state) {
            _VoiceState.listening => .25 + .5 * level,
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
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFAD61), Color(0xFFF16622), Color(0xFFBD4C1E)],
        ).createShader(Rect.fromLTWH(60, 40, 80, 75)),
    );
    final gaze = state == _VoiceState.thinking && !muted
        ? math.sin(phase) * 3
        : 0.0;
    final blink = !muted && progress > .94 && progress < .97;
    final eyes = Paint()..color = Color(0xFF552418);
    for (final x in [86.0, 114.0]) {
      if (blink) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(x + gaze, 81), width: 7, height: 2),
            Radius.circular(2),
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
          center: Offset(100, 95),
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
      oldDelegate.level != level ||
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
          minimumSize: Size(50, 50),
        ),
        icon: Icon(icon),
      ),
    ],
  );
}
