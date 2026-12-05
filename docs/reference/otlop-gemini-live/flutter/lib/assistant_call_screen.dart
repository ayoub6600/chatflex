import 'package:customer/app/blind_mode/blind_mode.dart';
import 'package:customer/app/support_assistant/assistant_call_controller.dart';
import 'package:customer/app/support_assistant/assistant_controller.dart';
import 'package:customer/app/support_assistant/assistant_models.dart';
import 'package:customer/app/support_assistant/call_display.dart';
import 'package:customer/app/support_assistant/widgets/call_display_view.dart';
import 'package:customer/app/support_assistant/widgets/assistant_widgets.dart';
import 'package:customer/themes/app_them_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:get/get.dart';

/// Starts (or returns to) the call with [agent] and shows the call screen. [handsFree] («يا أطلب») and blind mode start
/// on the loudspeaker; a call tapped in the app starts at the earpiece like a phone call.
void openAssistantCall(AssistantAgent agent, {bool handsFree = false}) {
  final call = AssistantCallController.begin(agent, handsFree: handsFree || BlindMode.isOn);
  Get.to(() => AssistantCallScreen(call: call), routeName: AssistantRoutes.call, fullscreenDialog: true, preventDuplicates: true);
}

class AssistantCallScreen extends StatefulWidget {
  const AssistantCallScreen({super.key, required this.call});

  final AssistantCallController call;

  @override
  State<AssistantCallScreen> createState() => _AssistantCallScreenState();
}

class _AssistantCallScreenState extends State<AssistantCallScreen> {
  AssistantCallController get c => widget.call;
  final List<Worker> _workers = [];
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _workers.add(ever<bool>(c.dismiss, (d) {
      if (d) _pop();
    }));
    _workers.add(ever<bool>(c.transferring, (t) {
      if (t) _announce('sa_transferring'.trParams({'name': c.currentAgent.value.name}));
    }));
    _workers.add(ever<CallPhase>(c.phase, (p) {
      // VoiceOver/TalkBack: say what the screen shows («سارة ردّت», «انتهت المكالمة»)
      if (p == CallPhase.live) {
        _announce((c.agent.isFemale ? 'sa_picked_up' : 'sa_picked_up_m').trParams({'name': c.agent.name}));
      } else if (p == CallPhase.ended) {
        _announce(c.error.value ?? 'sa_call_ended_announce'.tr);
      }
      // A normal end closes the screen after a short "ended" moment; a failure stays until the customer closes it, and
      // so do photos the agent showed (their «افتح» still works after the call).
      if (p == CallPhase.ended && c.error.value == null && !c.handingOff.value && c.display.value == null) {
        Future.delayed(const Duration(milliseconds: 1100), _pop);
      }
    }));
  }

  void _announce(String message) {
    if (!mounted) return;
    final view = View.maybeOf(context);
    if (view != null) SemanticsService.sendAnnouncement(view, message, Directionality.of(context));
  }

  /// Closes THIS screen, even when a page opened from the photos («افتح») is on top of it.
  void _pop() {
    if (_popped || !mounted) return;
    _popped = true;
    final route = ModalRoute.of(context);
    if (route == null || route.isCurrent) {
      Navigator.of(context).maybePop();
    } else if (route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  void dispose() {
    for (final w in _workers) {
      w.dispose();
    }
    super.dispose();
  }

  String _fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF14110F),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A2416), Color(0xFF14110F)]),
        ),
        child: SafeArea(
          child: Column(children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: IconButton(
                tooltip: 'sa_minimize'.tr,
                // the call goes on in the background (green pill)
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white70, size: 32),
              ),
            ),
            Expanded(
              child: Obx(() {
                final d = c.display.value;
                return AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  child: d == null ? KeyedSubtree(key: const ValueKey('voice'), child: _voiceView()) : _photosView(d),
                );
              }),
            ),
            Obx(() => c.error.value == null
                ? const SizedBox(height: 8)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
                    child: Text(c.error.value!,
                        semanticsLabel: c.error.value!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFFB487), fontSize: 14)),
                  )),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 6, 28, 24),
              child: Obx(() {
                final ended = c.phase.value == CallPhase.ended || c.phase.value == CallPhase.failed;
                return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  _CallButton(
                    icon: c.muted.value ? Icons.mic_off_rounded : Icons.mic_rounded,
                    label: c.muted.value ? 'sa_unmute'.tr : 'sa_mute'.tr,
                    active: c.muted.value,
                    toggled: c.muted.value,
                    onTap: ended ? null : c.toggleMute,
                  ),
                  _CallButton(
                    icon: ended ? Icons.close_rounded : Icons.call_end_rounded,
                    label: ended ? 'sa_close'.tr : 'sa_hang_up'.tr,
                    hint: ended ? null : 'sa_hang_up_hint'.tr,
                    color: ended ? Colors.white24 : const Color(0xFFE53935),
                    big: true,
                    onTap: ended ? _pop : () => c.hangUp(),
                  ),
                  _CallButton(
                    icon: c.speaker.value ? Icons.volume_up_rounded : Icons.phone_in_talk_rounded,
                    label: 'sa_speaker'.tr,
                    active: c.speaker.value,
                    toggled: c.speaker.value,
                    onTap: ended ? null : c.toggleSpeaker,
                  ),
                ]);
              }),
            ),
          ]),
        ),
      ),
    );
  }

  /// The call as before: big avatar, name, state, the last captions and the cart.
  Widget _voiceView() => Column(children: [
        const SizedBox(height: 8),
        // the agent can change mid-call (a transfer to a colleague)
        ExcludeSemantics(child: Obx(() => _PulsingAvatar(agent: c.currentAgent.value, speaking: c.agentSpeaking.value))),
        const SizedBox(height: 16),
        Obx(() => Text(c.currentAgent.value.name, style: const TextStyle(color: Colors.white, fontSize: 26, fontFamily: AppThemeData.bold))),
        const SizedBox(height: 2),
        Text('sa_team_title'.tr, style: const TextStyle(color: Colors.white60, fontSize: 14)),
        const SizedBox(height: 4),
        // Transparency: realistic voice, but never presented as a human.
        const AssistantAiLabel(onDark: true),
        const SizedBox(height: 10),
        _statusText(),
        Obx(() => c.recording.value ? const Padding(padding: EdgeInsets.only(top: 6), child: CallRecordedBadge()) : const SizedBox.shrink()),
        const SizedBox(height: 14),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Obx(() {
              final cart = c.cart.value;
              final lines = c.captions.toList();
              return ListView(
                reverse: true,
                children: [
                  if (cart != null && !cart.isEmpty)
                    Padding(padding: const EdgeInsets.only(top: 10), child: AssistantCartCard(cart: cart, compact: true, onDark: true)),
                  for (final l in lines.reversed.take(4))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(
                        l.role == 'user' ? '«${l.text.trim()}»' : l.text.trim(),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: l.role == 'user' ? Colors.white60 : Colors.white, fontSize: l.role == 'user' ? 14 : 16, height: 1.35),
                      ),
                    ),
                ],
              );
            }),
          ),
        ),
      ]);

  /// «وريني الصور»: the agent moves to a small header and the photos take the screen; the agent's last sentence stays
  /// readable under them.
  Widget _photosView(CallDisplay d) => Column(key: const ValueKey('photos'), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Row(children: [
            ExcludeSemantics(
              child: Obx(() => AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    padding: EdgeInsets.all(c.agentSpeaking.value ? 5 : 2),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: AppThemeData.primary300.withValues(alpha: c.agentSpeaking.value ? .35 : .12)),
                    child: AgentAvatar(agent: c.currentAgent.value, size: 46),
                  )),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Obx(() => Text(c.currentAgent.value.name, style: const TextStyle(color: Colors.white, fontSize: 18, fontFamily: AppThemeData.bold))),
                _statusText(small: true),
                Obx(() => c.recording.value ? const Padding(padding: EdgeInsets.only(top: 2), child: CallRecordedBadge()) : const SizedBox.shrink()),
              ]),
            ),
          ]),
        ),
        Expanded(
          child: Obx(() {
            final live = c.phase.value == CallPhase.live;
            return CallDisplayPanel(
              display: d,
              onClose: () => c.display.value = null,
              speakerHint: live && c.atEarpiece.value && !c.speaker.value,
              onSpeaker: live ? c.toggleSpeaker : null,
            );
          }),
        ),
        Obx(() {
          final agentLines = c.captions.where((l) => l.role == 'agent');
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
            child: Text(agentLines.isEmpty ? '' : agentLines.last.text.trim(),
                maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.35)),
          );
        }),
      ]);

  // the state is announced when it changes; the running timer itself is not (it would talk every second)
  Widget _statusText({bool small = false}) => Obx(() => Semantics(
        liveRegion: c.phase.value != CallPhase.live,
        child: Text(_status(),
            style: TextStyle(color: small ? Colors.white70 : Colors.white, fontSize: small ? 13 : 15, fontFeatures: const [FontFeature.tabularFigures()])),
      ));

  String _status() {
    if (c.transferring.value) return 'sa_transferring'.trParams({'name': c.currentAgent.value.name});
    if (c.handingOff.value) return 'sa_opening_order'.tr;
    switch (c.phase.value) {
      case CallPhase.connecting:
        return 'sa_connecting'.tr;
      case CallPhase.ringing:
        return 'sa_ringing'.tr;
      case CallPhase.live:
        final left = c.maxSeconds.value - c.seconds.value;
        return left <= 30 ? '${_fmt(c.seconds.value)} · ${'sa_seconds_left'.trParams({'n': '$left'})}' : _fmt(c.seconds.value);
      case CallPhase.ending:
      case CallPhase.ended:
        return 'sa_call_ended'.tr;
      case CallPhase.failed:
        return 'sa_call_failed_short'.tr;
    }
  }
}

/// «🔴 المكالمة مسجلة»: shown while both voices are really being recorded (Team calls v2), small and quiet.
class CallRecordedBadge extends StatelessWidget {
  const CallRecordedBadge({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'sa_recorded'.tr,
        child: ExcludeSemantics(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.fiber_manual_record_rounded, size: 10, color: Color(0xFFE53935)),
            const SizedBox(width: 4),
            Text('sa_recorded'.tr, style: const TextStyle(color: Colors.white54, fontSize: 12)),
          ]),
        ),
      );
}

class _PulsingAvatar extends StatelessWidget {
  const _PulsingAvatar({required this.agent, required this.speaking});

  final AssistantAgent agent;
  final bool speaking;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        padding: EdgeInsets.all(speaking ? 12 : 6),
        decoration: BoxDecoration(shape: BoxShape.circle, color: AppThemeData.primary300.withValues(alpha: speaking ? .28 : .12)),
        child: AgentAvatar(agent: agent, size: 132),
      );
}

class _CallButton extends StatelessWidget {
  const _CallButton(
      {required this.icon, required this.label, this.onTap, this.active = false, this.color, this.big = false, this.hint, this.toggled});

  final IconData icon;
  final String label;
  final String? hint;
  final bool? toggled; // mute / speaker: VoiceOver says on or off
  final VoidCallback? onTap;
  final bool active;
  final Color? color;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final size = big ? 74.0 : 60.0;
    final bg = color ?? (active ? Colors.white : Colors.white.withValues(alpha: .14));
    final fg = color != null ? Colors.white : (active ? const Color(0xFF14110F) : Colors.white);
    // One element for VoiceOver/TalkBack: «كتم، زر» / «السماعة، مفعّل» / «إنهاء، اضغط مرتين باش تسكّر الخط».
    return Semantics(
        button: true,
        enabled: onTap != null,
        label: label,
        hint: hint,
        toggled: toggled,
        onTap: onTap,
        child: ExcludeSemantics(
            child: Opacity(
          opacity: onTap == null ? .45 : 1,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Material(
              color: bg,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onTap,
                child: SizedBox(width: size, height: size, child: Icon(icon, color: fg, size: big ? 34 : 26)),
              ),
            ),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ]),
        )));
  }
}
