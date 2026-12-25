import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import '../../links/current_location.dart';
import 'live_call.dart';
import 'live_camera.dart';
import 'live_protocol.dart';
import 'screen_share.dart';
import 'translate_language.dart';
import 'voice_choice.dart';

/// Voice chat (Gemini Live) like ChatGPT's: the octopus talking with its
/// mouth following its voice, the conversation as bubbles, mute and close.
class LiveCallScreen extends StatefulWidget {
  const LiveCallScreen({
    super.key,
    required this.call,
    required this.voice,
    this.translate,
    this.screen,
    this.drive = false,
    this.look = OctopusLook.classic,
  });

  /// «شخصيتي»: the character the customer chose and dressed.
  final OctopusLook look;

  /// «في السيارة»: hands-free for driving. Nothing to read, big buttons, and the
  /// octopus answers in one short sentence.
  final bool drive;

  final LiveCall call;

  /// Screen sharing (iPhone); none on other platforms or in tests.
  final ScreenShare? screen;

  /// The voice in use. Picking another closes this screen with a
  /// [LiveRestart], and the chat opens a fresh voice chat in that voice.
  final LiveVoice voice;

  /// Interpreter mode's language, or null for the normal voice chat.
  /// Switching it also closes this screen with a [LiveRestart].
  final TranslateLanguage? translate;

  @override
  State<LiveCallScreen> createState() => _LiveCallScreenState();
}

class _LiveCallScreenState extends State<LiveCallScreen> {
  LiveCall get call => widget.call;

  ScreenShare? _screen;
  StreamSubscription<Map<Object?, Object?>>? _screenEvents;

  /// The person is sharing their screen with the octopus.
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    call.addListener(_changed);
    _screen = widget.screen ?? (ScreenShare.available ? ScreenShare() : null);
    _screenEvents = _screen?.events.listen(_onScreen, onError: (_) {});
  }

  @override
  void dispose() {
    call.removeListener(_changed);
    unawaited(_screenEvents?.cancel());
    super.dispose();
  }

  void _onScreen(Map<Object?, Object?> event) {
    if (event['type'] == 'frame') {
      final jpeg = event['jpeg'];
      if (jpeg is Uint8List) {
        call.sendFrame(jpeg, changed: event['changed'] != false);
      }
      return;
    }
    if (event['type'] == 'state' && mounted) {
      final on = event['sharing'] == true;
      if (on && !_sharing) {
        // One picture source at a time: the screen replaces the camera.
        setState(() => _camera = false);
        call.screenOpened();
      }
      setState(() => _sharing = on);
    }
  }

  Future<void> _shareScreen() async {
    final screen = _screen;
    if (screen == null) return;
    if (!_sharing) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            ScreenShare.android
                ? context.l10n.liveScreenHintAndroid.called
                : context.l10n.liveScreenHint.called,
          ),
        ),
      );
    }
    // The system's own sheet or dialog starts or stops sharing.
    await screen.pick();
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
    // Sharing ends with the call (on iPhone, Apple's sheet with «Stop Broadcast»).
    if (_sharing) unawaited(_screen?.stop());
    Navigator.of(context).maybePop();
  }

  Future<void> _changeVoice() async {
    final picked = await pickLiveVoice(context, widget.voice);
    if (picked == null || picked.id == widget.voice.id || !mounted) return;
    await saveLiveVoice(picked);
    if (_left || !mounted) return;
    _left = true;
    await _restart(LiveRestart(picked, translate: widget.translate));
  }

  /// Interpreter mode: pick the other person's language (or another one).
  Future<void> _pickLanguage() async {
    final picked = await pickTranslateLanguage(
      context,
      current: widget.translate,
    );
    if (picked == null || picked.code == widget.translate?.code || !mounted) {
      return;
    }
    await saveTranslateLanguage(picked);
    if (_left || !mounted) return;
    _left = true;
    await _restart(LiveRestart(widget.voice, translate: picked));
  }

  /// Driving mode on or off (a fresh call, the octopus told how to behave).
  Future<void> _toggleDrive() async {
    if (_left || !mounted) return;
    _left = true;
    await _restart(LiveRestart(widget.voice, drive: !widget.drive));
  }

  /// Back from the interpreter to the normal voice chat.
  Future<void> _exitTranslate() async {
    if (_left || !mounted) return;
    _left = true;
    await _restart(LiveRestart(widget.voice));
  }

  Future<void> _restart(LiveRestart next) async {
    if (_sharing) unawaited(_screen?.stop());
    await call.hangUp();
    if (mounted) Navigator.of(context).pop(next);
  }

  bool _locating = false;

  /// «استعمل موقعي الحالي» during the call: the sharing page opens over it
  /// and the ride is prepared as soon as the location arrives.
  Future<void> _shareLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    final got = await shareCurrentLocation(call.api, active: () => mounted);
    if (!mounted) return;
    setState(() => _locating = false);
    if (got) {
      call.locationArrived();
    } else {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(context.l10n.locateFailed)));
    }
  }

  /// The camera is open: the octopus sees what is in front of the person.
  bool _camera = false;

  final _cameraControl = LiveCameraController();

  void _toggleCamera() {
    setState(() => _camera = !_camera);
    if (_camera) {
      call.cameraOpened();
    } else {
      call.setGuiding(false);
      call.setEyes(false);
    }
  }

  /// «عيون الأخطبوط»: opens the camera if needed and lets the octopus watch
  /// and speak up by itself; a second tap stops the watching.
  void _toggleEyes() {
    if (call.eyes) {
      call.setEyes(false);
      return;
    }
    if (_sharing) unawaited(_screen?.stop());
    if (!_camera) setState(() => _camera = true);
    call.setEyes(true);
  }

  /// «اقرالي» and «ترجملي» want small print: one sharp frame from the camera.
  void _askSharp(String note) {
    if (_camera) _cameraControl.requestSharp();
    call.ask(note);
  }

  Future<void> _hangUp() async {
    await call.hangUp();
    _leave();
  }

  String _status(ChatFlexLocalizations l10n) => switch (call.state) {
    LiveCallState.connecting => l10n.liveConnecting.called,
    LiveCallState.failed =>
      call.errorCode == 'voice_limit' ? l10n.liveLimit : l10n.liveFailed,
    LiveCallState.ended => l10n.liveEnded,
    LiveCallState.talking =>
      call.speaking
          ? (widget.translate != null
                ? l10n.translateSpeaking
                : l10n.liveSpeaking)
          : call.muted
          ? l10n.liveMuted
          : (widget.translate != null
                ? l10n.translateListening
                : l10n.liveListening),
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final size = MediaQuery.sizeOf(context);
    final character = math.min(size.width * .62, size.height * .3);
    const ivory = ChatFlexColors.warmIvory;
    final mood = switch (call.state) {
      LiveCallState.connecting => OctopusMood.thinking,
      LiveCallState.talking =>
        call.speaking ? OctopusMood.speaking : OctopusMood.listening,
      _ => OctopusMood.resting,
    };
    final lines = [
      for (final line in call.lines)
        if (line.text.trim().isNotEmpty) line,
    ];
    final translate = widget.translate;
    final drive = widget.drive && translate == null;
    final task = call.task;
    final recent = lines.skip(lines.length > 6 ? lines.length - 6 : 0).toList();
    Widget chip({
      required Key key,
      required String tooltip,
      required IconData icon,
      required String label,
      required VoidCallback onPressed,
      bool active = false,
    }) => ActionChip(
      key: key,
      tooltip: tooltip,
      avatar: Icon(
        icon,
        size: 18,
        color: active ? ChatFlexColors.carbon : ivory,
      ),
      label: Text(label),
      labelStyle: TextStyle(color: active ? ChatFlexColors.carbon : ivory),
      backgroundColor: active ? ivory : Colors.white.withValues(alpha: .1),
      side: BorderSide.none,
      shape: const StadiumBorder(),
      onPressed: onPressed,
    );
    return Material(
      key: const ValueKey('live-call'),
      color: ChatFlexColors.carbon,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(
                translate != null
                    ? l10n.translateMode(translate.label)
                    : drive
                    ? l10n.liveDriveMode
                    : l10n.liveCallMode,
                key: const ValueKey('live-mode'),
                textAlign: TextAlign.center,
                style: TextStyle(color: ivory.withValues(alpha: .55)),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                chip(
                  key: const ValueKey('live-voice'),
                  tooltip: l10n.voiceChange,
                  icon: Icons.record_voice_over_rounded,
                  label: widget.voice.label(l10n),
                  onPressed: _changeVoice,
                ),
                chip(
                  key: const ValueKey('live-translate'),
                  tooltip: translate == null
                      ? l10n.translateTitle
                      : l10n.translateChange,
                  icon: Icons.translate_rounded,
                  label: translate == null
                      ? l10n.translateChip
                      : translate.label,
                  active: translate != null,
                  onPressed: _pickLanguage,
                ),
                if (translate == null && !drive)
                  chip(
                    key: const ValueKey('live-eyes'),
                    tooltip: l10n.liveEyesTooltip.called,
                    icon: Icons.remove_red_eye_rounded,
                    label: l10n.liveEyesChip.called,
                    active: call.eyes,
                    onPressed: _toggleEyes,
                  ),
                if (translate == null)
                  chip(
                    key: const ValueKey('live-drive'),
                    tooltip: l10n.liveDriveTooltip,
                    icon: Icons.directions_car_rounded,
                    label: l10n.liveDriveChip,
                    active: drive,
                    onPressed: _toggleDrive,
                  ),
                if (translate != null)
                  chip(
                    key: const ValueKey('live-translate-exit'),
                    tooltip: l10n.translateExit,
                    icon: Icons.close_rounded,
                    label: l10n.translateExit,
                    onPressed: _exitTranslate,
                  ),
              ],
            ),
            Expanded(
              flex: 5,
              child: _camera
                  // The octopus beside the camera, reaching toward it and
                  // looking at what it sees.
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 16, 0),
                      child: Row(
                        textDirection: TextDirection.ltr,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          OctopusCharacter(
                            mood: mood,
                            level: call.speaking ? .6 : .2,
                            mouth: call.mouth,
                            feeling: call.feeling,
                            size: math.min(size.width * .26, 110),
                            pointAt: const Offset(1, -.5),
                            look: widget.look,
                          ),
                          Expanded(
                            child: Center(
                              child: LiveCameraView(
                                controller: _cameraControl,
                                onFrame: (jpeg, {required changed}) =>
                                    call.sendFrame(jpeg, changed: changed),
                                onFailed: () {
                                  if (!mounted) return;
                                  setState(() => _camera = false);
                                  call.setGuiding(false);
                                  call.setEyes(false);
                                  ScaffoldMessenger.maybeOf(context)
                                      ?.showSnackBar(
                                        SnackBar(
                                          content: Text(l10n.liveCameraFailed),
                                        ),
                                      );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Center(
                      child: OctopusCharacter(
                        mood: mood,
                        level: call.speaking ? .6 : .2,
                        mouth: call.mouth,
                        feeling: call.feeling,
                        size: drive ? character * 1.15 : character,
                        look: widget.look,
                      ),
                    ),
            ),
            // Quick asks about what the octopus sees, like the big assistants.
            if ((_camera || _sharing) &&
                call.state == LiveCallState.talking &&
                translate == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: Wrap(
                  key: const ValueKey('live-vision-asks'),
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    chip(
                      key: const ValueKey('live-ask-look'),
                      tooltip: l10n.liveAskLook,
                      icon: Icons.visibility_rounded,
                      label: l10n.liveAskLook,
                      onPressed: () => call.ask(LiveCall.lookNote),
                    ),
                    chip(
                      key: const ValueKey('live-ask-read'),
                      tooltip: l10n.liveAskRead,
                      icon: Icons.document_scanner_rounded,
                      label: l10n.liveAskRead,
                      onPressed: () => _askSharp(LiveCall.readNote),
                    ),
                    chip(
                      key: const ValueKey('live-ask-translate'),
                      tooltip: l10n.liveAskTranslate,
                      icon: Icons.g_translate_rounded,
                      label: l10n.liveAskTranslate,
                      onPressed: () => _askSharp(LiveCall.translateNote),
                    ),
                    if (_camera)
                      chip(
                        key: const ValueKey('live-ask-guide'),
                        tooltip: l10n.liveAskGuide,
                        icon: Icons.checklist_rounded,
                        label: l10n.liveAskGuide,
                        active: call.guiding,
                        onPressed: () => call.setGuiding(!call.guiding),
                      ),
                  ],
                ),
              ),
            Text(
              _status(l10n),
              key: const ValueKey('live-status'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: ivory,
                fontSize: drive ? 22 : 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            if (task != null)
              _TaskCard(
                key: const ValueKey('live-task'),
                task: task,
                busy: _locating,
                onTap: task.state == 'locate' ? _shareLocation : null,
                onClose: call.dismissTask,
              ),
            // The conversation so far, newest at the bottom, like a chat.
            Expanded(
              flex: 4,
              child: ShaderMask(
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black],
                  stops: [0, .35],
                ).createShader(rect),
                blendMode: BlendMode.dstIn,
                child: ListView(
                  key: const ValueKey('live-transcript'),
                  reverse: true,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  children: [
                    for (final line
                        in (drive
                            ? recent.reversed
                                  .where((line) => line.role != 'user')
                                  .take(1)
                            : recent.reversed))
                      _Bubble(
                        text: line.text,
                        mine: line.role == 'user',
                        // The translation, big enough for the other person
                        // to read across the table.
                        large:
                            (translate != null || drive) && line.role != 'user',
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 8, 32, 24),
              child: Row(
                textDirection: TextDirection.ltr,
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _Round(
                    key: const ValueKey('live-mute'),
                    tooltip: call.muted ? l10n.voiceUnmute : l10n.voiceMute,
                    icon: call.muted
                        ? Icons.mic_off_rounded
                        : Icons.mic_none_rounded,
                    active: call.muted,
                    onPressed: call.state == LiveCallState.talking
                        ? call.toggleMute
                        : null,
                  ),
                  if (!drive)
                    _Round(
                      key: const ValueKey('live-camera-button'),
                      tooltip: _camera ? l10n.liveCameraOff : l10n.liveCameraOn,
                      icon: _camera
                          ? Icons.videocam_off_rounded
                          : Icons.videocam_rounded,
                      active: _camera,
                      onPressed: call.state == LiveCallState.talking
                          ? _toggleCamera
                          : null,
                    ),
                  if (_screen != null && !drive)
                    _Round(
                      key: const ValueKey('live-screen-button'),
                      tooltip: _sharing
                          ? l10n.liveScreenOff
                          : l10n.liveScreenOn,
                      icon: _sharing
                          ? Icons.stop_screen_share_rounded
                          : Icons.screen_share_rounded,
                      active: _sharing,
                      onPressed: call.state == LiveCallState.talking
                          ? _shareScreen
                          : null,
                    ),
                  _Round(
                    key: const ValueKey('live-hangup'),
                    tooltip: l10n.liveHangUp,
                    icon: Icons.close_rounded,
                    onPressed: _hangUp,
                    size: drive ? 92 : 64,
                    danger: drive,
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

/// One line of the voice chat: the octopus on the left, the person on the right.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.mine, this.large = false});

  final String text;
  final bool mine;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .78,
        ),
        decoration: BoxDecoration(
          color: mine
              ? ChatFlexColors.orange.withValues(alpha: .9)
              : Colors.white.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          text.trim(),
          style: TextStyle(
            color: ChatFlexColors.warmIvory,
            height: 1.45,
            fontSize: large ? 21 : null,
            fontWeight: large ? FontWeight.w600 : null,
          ),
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
    this.size = 64,
    this.danger = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool active;
  final double size;

  /// Red, like a phone's hang-up button (driving mode).
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final background = danger
        ? const Color(0xFFE5484D)
        : active
        ? ChatFlexColors.warmIvory
        : Colors.white.withValues(alpha: .12);
    final foreground = active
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
            width: size,
            height: size,
            child: Icon(icon, color: foreground, size: size * .44),
          ),
        ),
      ),
    );
  }
}

/// What the octopus is doing for the person: an order waiting for their yes,
/// a placed order, a note written to the chat, today's prices.
class _TaskCard extends StatelessWidget {
  const _TaskCard({
    super.key,
    required this.task,
    required this.onClose,
    this.onTap,
    this.busy = false,
  });

  final LiveTask task;
  final VoidCallback onClose;

  /// The card is a button («استعمل موقعي الحالي»).
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final icon = switch (task.icon) {
      'taxi' => Icons.local_taxi_rounded,
      'location' => Icons.my_location_rounded,
      'food' => Icons.restaurant_rounded,
      'done' => Icons.check_circle_rounded,
      'cancel' => Icons.cancel_rounded,
      'track' => Icons.delivery_dining_rounded,
      'market' => Icons.trending_up_rounded,
      'chat' => Icons.chat_bubble_rounded,
      'reminder' => Icons.alarm_rounded,
      _ => Icons.auto_awesome_rounded,
    };
    final waiting = task.state == 'waiting';
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: Material(
        color: Colors.white.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: busy ? null : onTap,
          leading: busy
              ? const SizedBox.square(
                  dimension: 30,
                  child: CircularProgressIndicator(strokeWidth: 3),
                )
              : Icon(icon, color: ChatFlexColors.orange, size: 30),
          title: Text(
            task.title,
            style: const TextStyle(
              color: ChatFlexColors.warmIvory,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            waiting
                ? '${task.subtitle}\n${context.l10n.liveTaskSayYes}'
                : task.subtitle,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ChatFlexColors.warmIvory.withValues(alpha: .75),
            ),
          ),
          trailing: IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            icon: const Icon(Icons.close_rounded),
            color: ChatFlexColors.warmIvory.withValues(alpha: .6),
            onPressed: onClose,
          ),
        ),
      ),
    );
  }
}
