import 'dart:async';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../chat/pictures.dart';
import 'voice_session.dart';

/// Full-screen, hands-free voice conversation with the ChatFlex octopus.
class VoiceCallScreen extends StatefulWidget {
  const VoiceCallScreen({
    super.key,
    required this.session,
    this.reducedVoice = false,
    this.look = OctopusLook.classic,
  });
  final VoiceSession session;

  /// «شخصيتي»: the character the customer chose and dressed.
  final OctopusLook look;

  /// The plan's voice minutes are used up, so replies use the phone's own
  /// voice until the plan is renewed.
  final bool reducedVoice;

  /// The screen pops with this result when the person taps "See plans".
  static const subscribe = 'subscribe';
  @override
  State<VoiceCallScreen> createState() => _VoiceCallScreenState();
}

class _VoiceCallScreenState extends State<VoiceCallScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.session.addListener(_refresh);
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        widget.session.begin(Localizations.localeOf(context).languageCode),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.session.removeListener(_refresh);
    unawaited(widget.session.close());
    _pulse.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final session = widget.session;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(session.interrupt());
    }
    // Coming back from Settings after granting the microphone: listen again.
    if (state == AppLifecycleState.resumed &&
        session.phase == VoicePhase.failed &&
        session.problem == VoiceProblem.permission) {
      unawaited(session.start(Localizations.localeOf(context).languageCode));
    }
  }

  OctopusMood get _mood => switch (widget.session.phase) {
    VoicePhase.listening || VoicePhase.starting => OctopusMood.listening,
    VoicePhase.thinking => OctopusMood.thinking,
    VoicePhase.speaking || VoicePhase.greeting => OctopusMood.speaking,
    VoicePhase.paused || VoicePhase.failed => OctopusMood.resting,
    VoicePhase.ready || VoicePhase.closed => OctopusMood.idle,
  };

  String _status(ChatFlexLocalizations l10n) {
    final session = widget.session;
    return switch (session.phase) {
      VoicePhase.ready => l10n.voiceReady.called,
      VoicePhase.greeting => l10n.voiceGreetingStatus,
      VoicePhase.starting => l10n.voiceStarting,
      VoicePhase.listening => l10n.listeningStatus,
      VoicePhase.thinking => l10n.thinkingStatus,
      VoicePhase.speaking => l10n.speakingStatus,
      VoicePhase.paused => l10n.voicePausedStatus.called,
      VoicePhase.failed => switch (session.problem) {
        VoiceProblem.permission => l10n.voicePermissionError,
        VoiceProblem.language => l10n.voiceLanguageError,
        VoiceProblem.delivery => l10n.voiceDeliveryError,
        VoiceProblem.playback => l10n.voicePlaybackError.called,
        VoiceProblem.limit => l10n.voiceLimitReached,
        _ => l10n.voiceRecognitionError.called,
      },
      VoicePhase.closed => l10n.close,
    };
  }

  String? _hint(ChatFlexLocalizations l10n) => switch (widget.session.phase) {
    VoicePhase.speaking ||
    VoicePhase.greeting => l10n.voiceTapToInterrupt.called,
    VoicePhase.listening => l10n.voiceTapToSend.called,
    _ => null,
  };

  /// Leaves at once; the microphone and voice are released in the background
  /// (some engines take a moment to stop).
  void _close() {
    unawaited(widget.session.close());
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = widget.session;
    final size = MediaQuery.sizeOf(context);
    final character = math.min(size.width * .62, size.height * .34);
    final status = _status(l10n);
    final hint = _hint(l10n);
    final listening = session.phase == VoicePhase.listening;
    final glow = switch (session.phase) {
      VoicePhase.listening => .35 + session.level * .5,
      VoicePhase.speaking || VoicePhase.greeting => .55,
      VoicePhase.thinking => .3,
      _ => .18,
    };
    const ivory = ChatFlexColors.warmIvory;
    return Material(
      color: ChatFlexColors.carbon,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -.25),
            radius: 1.1,
            colors: [Color(0xFF2E2724), ChatFlexColors.carbon],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: l10n.close,
                      onPressed: _close,
                      icon: const Icon(Icons.keyboard_arrow_down_rounded),
                      color: ivory,
                      iconSize: 30,
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          const Text(
                            'ChatFlex',
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              color: ivory,
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                              letterSpacing: .2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.voiceDeviceMode,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ivory.withValues(alpha: .5),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Semantics(
                        button: true,
                        label: l10n.octopusSemantics(status),
                        onTap: session.tap,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: session.tap,
                          child: Center(
                            child: AnimatedBuilder(
                              animation: _pulse,
                              builder: (context, child) => CustomPaint(
                                painter: _AuraPainter(
                                  progress: _pulse.value,
                                  glow: glow,
                                  rings: listening,
                                  level: session.level,
                                ),
                                child: child,
                              ),
                              child: Padding(
                                padding: EdgeInsets.all(character * .18),
                                child: OctopusCharacter(
                                  mood: _mood,
                                  level: session.level,
                                  mouth: () => session.device.mouth,
                                  size: character,
                                  look: widget.look,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (widget.reducedVoice)
                      Positioned(
                        top: 8,
                        left: 24,
                        right: 24,
                        child: GlassPanel(
                          key: const ValueKey('voice-reduced-notice'),
                          tint: ChatFlexColors.amber,
                          shadow: false,
                          borderRadius: BorderRadius.circular(14),
                          child: Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                unawaited(session.close());
                                Navigator.of(context)
                                    .maybePop(VoiceCallScreen.subscribe);
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.speed_rounded,
                                      color: ChatFlexColors.amber,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        l10n.voiceReducedNotice,
                                        style: const TextStyle(
                                          color: ivory,
                                          fontSize: 12.5,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Column(
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: Text(
                        status,
                        key: ValueKey(status),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: session.phase == VoicePhase.failed
                              ? ChatFlexColors.amber
                              : ivory,
                          fontWeight: FontWeight.w700,
                          fontSize: 17,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _Captions(session: session),
                    if (hint != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        hint,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: ivory.withValues(alpha: .42),
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (session.phase == VoicePhase.failed &&
                        session.problem == VoiceProblem.permission) ...[
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: () => launchUrl(Uri.parse('app-settings:')),
                        icon: const Icon(Icons.settings_rounded),
                        label: Text(l10n.voiceOpenSettings),
                      ),
                    ],
                    if (session.phase == VoicePhase.failed &&
                        session.problem == VoiceProblem.limit) ...[
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        key: const ValueKey('voice-see-plans'),
                        onPressed: () {
                          unawaited(session.close());
                          Navigator.of(context)
                              .maybePop(VoiceCallScreen.subscribe);
                        },
                        icon: const Icon(Icons.workspace_premium_rounded),
                        label: Text(l10n.voiceSeePlans),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 22, 32, 18),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _RoundButton(
                      tooltip:
                          session.muted || session.phase == VoicePhase.paused
                          ? l10n.voiceUnmute
                          : l10n.voiceMute,
                      icon: session.muted || session.phase == VoicePhase.paused
                          ? Icons.mic_off_rounded
                          : Icons.mic_rounded,
                      background:
                          session.muted || session.phase == VoicePhase.paused
                          ? ivory
                          : Colors.transparent,
                      foreground:
                          session.muted || session.phase == VoicePhase.paused
                          ? ChatFlexColors.carbon
                          : ivory,
                      onPressed: session.toggleMute,
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Text(
                          l10n.voiceDevicePrivacy,
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ivory.withValues(alpha: .32),
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ),
                    _RoundButton(
                      tooltip: l10n.close,
                      icon: Icons.close_rounded,
                      background: const Color(0xFFBA3A35),
                      foreground: Colors.white,
                      onPressed: _close,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The last thing said, by you and by ChatFlex, like live captions.
class _Captions extends StatelessWidget {
  const _Captions({required this.session});
  final VoiceSession session;

  @override
  Widget build(BuildContext context) {
    final showYou =
        session.transcript.isNotEmpty &&
        [VoicePhase.listening, VoicePhase.thinking].contains(session.phase);
    final picture = _picture.firstMatch(session.reply);
    final text = showYou
        ? session.transcript
        : session.reply.replaceAll(_picture, '').replaceAll(_notes, '').trim();
    if (!showYou && picture != null) {
      // «وريني» during a call: the picture shows while the octopus talks about it.
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: () => openPicture(
              context,
              picture.group(1) ?? '',
              Uri.parse(picture.group(2)!),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Image.network(
                picture.group(2)!,
                height: 170,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => const SizedBox(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          _line(text, showYou),
        ],
      );
    }
    return _line(text, showYou);
  }

  static final _picture = RegExp(r'!\[([^\]\n]{0,300})\]\((https://[^\s)]+)\)');
  static final _notes = RegExp(r'\[\[[^\]]*\]\]');

  Widget _line(String text, bool showYou) {
    const ivory = ChatFlexColors.warmIvory;
    // Fixed height so the octopus never jumps while words come in.
    return SizedBox(
      height: 76,
      width: 520,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: Text(
          text,
          key: ValueKey(showYou),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: showYou
                ? ivory.withValues(alpha: .92)
                : const Color(0xFFFFC796),
            fontSize: 15,
            height: 1.6,
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.tooltip,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
  });
  final String tooltip;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final button = IconButton.filled(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        minimumSize: const Size(60, 60),
      ),
      iconSize: 26,
      icon: Icon(icon),
    );
    // A see-through button is frosted glass over the warm background.
    if (background.a > 0) return button;
    return GlassPanel(
      borderRadius: BorderRadius.circular(30),
      shadow: false,
      child: button,
    );
  }
}

/// Warm glow behind the octopus, with ripples while it listens.
class _AuraPainter extends CustomPainter {
  _AuraPainter({
    required this.progress,
    required this.glow,
    required this.rings,
    required this.level,
  });
  final double progress;
  final double glow;
  final bool rings;
  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            ChatFlexColors.orange.withValues(alpha: glow * .55),
            ChatFlexColors.orange.withValues(alpha: glow * .14),
            ChatFlexColors.orange.withValues(alpha: 0),
          ],
          stops: const [0, .55, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    if (!rings) return;
    for (var i = 0; i < 3; i++) {
      final wave = (progress + i / 3) % 1;
      canvas.drawCircle(
        center,
        radius * (.55 + .45 * wave) * (1 + level * .08),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = ChatFlexColors.amber.withValues(
            alpha: (1 - wave) * (.18 + level * .35),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AuraPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.glow != glow ||
      oldDelegate.rings != rings ||
      oldDelegate.level != level;
}
