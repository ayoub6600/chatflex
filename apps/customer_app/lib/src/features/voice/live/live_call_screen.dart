import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'live_call.dart';

/// The Gemini Live call: the octopus, live captions, mute, speaker, hang up.
class LiveCallScreen extends StatefulWidget {
  const LiveCallScreen({super.key, required this.call});

  final LiveCall call;

  @override
  State<LiveCallScreen> createState() => _LiveCallScreenState();
}

class _LiveCallScreenState extends State<LiveCallScreen> {
  LiveCall get call => widget.call;

  @override
  void initState() {
    super.initState();
    call.addListener(_changed);
  }

  @override
  void dispose() {
    call.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (call.state == LiveCallState.ended) _leave();
  }

  bool _left = false;

  /// Leaves the call screen once, however the call ended.
  void _leave() {
    if (_left || !mounted) return;
    _left = true;
    Navigator.of(context).maybePop();
  }

  Future<void> _hangUp() async {
    await call.hangUp();
    _leave();
  }

  String _status(ChatFlexLocalizations l10n) => switch (call.state) {
    LiveCallState.connecting => l10n.liveConnecting,
    LiveCallState.failed =>
      call.errorCode == 'voice_limit' ? l10n.liveLimit : l10n.liveFailed,
    LiveCallState.ended => l10n.liveEnded,
    LiveCallState.talking =>
      call.speaking
          ? l10n.liveSpeaking
          : call.muted
          ? l10n.liveMuted
          : l10n.liveListening,
  };

  static String _clock(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final size = MediaQuery.sizeOf(context);
    final character = math.min(size.width * .6, size.height * .32);
    const ivory = ChatFlexColors.warmIvory;
    final mood = switch (call.state) {
      LiveCallState.connecting => OctopusMood.thinking,
      LiveCallState.talking =>
        call.speaking ? OctopusMood.speaking : OctopusMood.listening,
      _ => OctopusMood.resting,
    };
    final caption = call.lines.isEmpty ? null : call.lines.last;
    return Material(
      key: const ValueKey('live-call'),
      color: ChatFlexColors.carbon,
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 16),
            const Text(
              'ChatFlex',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: ivory,
                fontWeight: FontWeight.w800,
                fontSize: 17,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              call.state == LiveCallState.talking
                  ? _clock(call.seconds)
                  : l10n.liveCallMode,
              key: const ValueKey('live-clock'),
              textDirection: TextDirection.ltr,
              style: TextStyle(color: ivory.withValues(alpha: .55)),
            ),
            Expanded(
              child: Center(
                child: OctopusCharacter(
                  mood: mood,
                  level: call.speaking ? .6 : .2,
                  size: character,
                ),
              ),
            ),
            Text(
              _status(l10n),
              key: const ValueKey('live-status'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: ivory,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 72,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: caption == null
                    ? null
                    : Text(
                        caption.text,
                        key: const ValueKey('live-caption'),
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ivory.withValues(
                            alpha: caption.role == 'model' ? .85 : .6,
                          ),
                          height: 1.5,
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
              child: Row(
                textDirection: TextDirection.ltr,
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _Round(
                    key: const ValueKey('live-mute'),
                    tooltip: call.muted ? l10n.voiceUnmute : l10n.voiceMute,
                    icon: call.muted
                        ? Icons.mic_off_rounded
                        : Icons.mic_rounded,
                    active: call.muted,
                    onPressed: call.state == LiveCallState.talking
                        ? call.toggleMute
                        : null,
                  ),
                  _Round(
                    key: const ValueKey('live-hangup'),
                    tooltip: l10n.liveHangUp,
                    icon: Icons.call_end_rounded,
                    danger: true,
                    onPressed: _hangUp,
                  ),
                  _Round(
                    key: const ValueKey('live-speaker'),
                    tooltip: l10n.liveSpeaker,
                    icon: call.speakerOn
                        ? Icons.volume_up_rounded
                        : Icons.phone_in_talk_rounded,
                    active: call.speakerOn,
                    onPressed: call.state == LiveCallState.talking
                        ? call.toggleSpeaker
                        : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Round extends StatelessWidget {
  const _Round({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.active = false,
    this.danger = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final background = danger
        ? const Color(0xFFE5484D)
        : active
        ? ChatFlexColors.warmIvory
        : Colors.white.withValues(alpha: .12);
    final foreground = danger
        ? Colors.white
        : active
        ? ChatFlexColors.carbon
        : ChatFlexColors.warmIvory;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: danger ? 72 : 60,
            height: danger ? 72 : 60,
            child: Icon(icon, color: foreground, size: danger ? 32 : 26),
          ),
        ),
      ),
    );
  }
}
