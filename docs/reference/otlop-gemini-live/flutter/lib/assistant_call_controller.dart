import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:customer/app/support_assistant/assistant_api.dart';
import 'package:customer/app/support_assistant/assistant_controller.dart';
import 'package:customer/app/support_assistant/assistant_handoff.dart';
import 'package:customer/app/support_assistant/assistant_rental_handoff.dart';
import 'package:customer/app/support_assistant/assistant_models.dart';
import 'package:customer/app/support_assistant/call_audio.dart';
import 'package:customer/app/support_assistant/call_card_recharge.dart';
import 'package:customer/app/support_assistant/call_display.dart';
import 'package:customer/app/support_assistant/call_quality.dart';
import 'package:customer/app/support_assistant/call_recordings.dart';
import 'package:customer/app/support_assistant/live_captions.dart';
import 'package:customer/app/support_assistant/live_protocol.dart';
import 'package:customer/app/support_assistant/mic_boost.dart';
import 'package:customer/app/support_assistant/recording_queue.dart' show RecordingKind;
import 'package:customer/app/support_assistant/team_ring_native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:get/get.dart';
import 'package:record/record.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// connecting = «جاري الاتصال…», ringing = ringback playing while the session connects, live = picked up.
enum CallPhase { connecting, ringing, live, ending, ended, failed }

/// Ambience level under the agent's voice, in dB relative to speech (the loop is normalised to speech level).
const double kAmbienceDb = -28;

/// Mic RMS that counts as the customer speaking for the silence watch (raw frame, before the boost), held for
/// [_speechFrames] frames in a row so a bump or a click does not count.
const double _speechRms = 0.015;
const int _speechFrames = 3;

/// Debug builds only, with the call's secrets removed: a release build never writes call details to the device log.
void _trace(String message) {
  if (kDebugMode) debugPrint(redactSecrets(message));
}

/// One live call with an agent (Gemini Live over a WebSocket, protocol as in voice-lab/site/index.html). Held by
/// AssistantController while the call is on, so it continues when the customer leaves the call screen or the app.
class AssistantCallController {
  /// [handsFree]: the call was started without the phone in the hand («يا أطلب», blind mode): it starts on the
  /// loudspeaker; every other call starts on the earpiece ([CallTuning.startOnSpeaker]).
  AssistantCallController(AssistantAgent agent, {this.incomingCallId, bool handsFree = false})
      : currentAgent = agent.obs,
        speaker = (handsFree || CallTuning.startOnSpeaker).obs,
        atEarpiece = (!(handsFree || CallTuning.startOnSpeaker)).obs,
        _gate = AdaptiveEchoGate(speaker: handsFree || CallTuning.startOnSpeaker);

  /// Who is on the line now: a transfer (transfer_to) hands the call to a colleague on the same call screen.
  final Rx<AssistantAgent> currentAgent;

  AssistantAgent get agent => currentAgent.value;

  /// Between two agents (hold tone, one ring): the screen says «نحوّلك لـ …».
  final RxBool transferring = false.obs;

  /// Set for a call the team placed (the customer answered a ring): no ringback, no ambience, the call endpoints.
  final String? incomingCallId;

  bool get isIncoming => incomingCallId != null;

  final Rx<CallPhase> phase = CallPhase.connecting.obs;
  final RxInt seconds = 0.obs;
  final RxInt maxSeconds = 300.obs;
  final RxBool muted = false.obs;
  /// The customer's choice (the 🔊 button). The call starts on the earpiece ([CallTuning.startOnSpeaker]).
  final RxBool speaker;

  /// The voice really comes out of the phone's earpiece now (native route report; false on the loudspeaker or a
  /// headset): the screen offers «شغّل السماعة» when there is something to look at.
  final RxBool atEarpiece;

  /// Both voices are being recorded now (Team calls v2: every call): the screen shows «🔴 المكالمة مسجلة».
  final RxBool recording = false.obs;

  /// What the agent put on the screen (`show_on_screen`: photos of rest houses / products); null = nothing shown.
  final Rxn<CallDisplay> display = Rxn<CallDisplay>();
  final RxBool agentSpeaking = false.obs;
  final RxBool handingOff = false.obs;
  final RxnString error = RxnString();
  final Rxn<AssistantCart> cart = Rxn<AssistantCart>();
  final RxList<CaptionLine> captions = <CaptionLine>[].obs;

  /// Set when the call screen must close itself right away (the order page is opening).
  final RxBool dismiss = false.obs;

  String? _sessionId;
  WebSocketChannel? _ws;
  StreamSubscription? _wsSub;
  StreamSubscription? _audioSub;
  Timer? _tick;
  Timer? _handoffTimer;
  Timer? _ringTimer;
  Timer? _setupTimeout;
  Timer? _heartbeat; // v3: a team call tells the server every 10 s that this phone is still in it
  bool _pickedUp = false;
  bool _ready = false; // greeting sent: mic frames go to the agent
  bool _setupDone = false;
  bool _ringsDone = false;
  bool _closing = false;
  String? _greeting;
  final RingPlan _ring = const RingPlan();
  bool _handoffPending = false;
  String? _rentalBookingId; // a rest house booked in this call: its page opens after the call
  String? _cardSaleId; // a card bought by voice in this call (buy_card): recharge_card acts on it
  bool _confirmSpoken = false;
  // The agent said goodbye (end_call): the line closes once its last words are heard, or 10 s later at the latest.
  DateTime? _endAskedAt;
  bool _endTurnDone = false;
  bool _rangOnce = false;
  bool _audioOn = false; // the native call audio started (the hang-up tone can play through it)
  String? _recordingId; // the call / session the running recording belongs to (a transfer starts a new one)
  DateTime? _recordingStartedAt; // the zero of the recording = of the transcript's `t`
  DateTime? _startedAt;
  final _clock = PlaybackClock();
  final _boost = MicBoost();
  final AdaptiveEchoGate _gate;
  var _silence = SilenceWatch();
  bool _agentTurnOpen = false; // the agent is producing a turn (audio or text) that has not completed yet
  bool _agentGreeted = false; // the first turn completed: the silence watch is armed
  int _toolsRunning = 0;
  int _loudFrames = 0;
  bool _ringLooping = false; // the native ring loop is on (else the rings are played one by one)
  bool _audioInterrupted = false; // iOS audio interruption (a phone call, Siri) between began and ended
  var _log = CaptionLog();
  AssistantTransfer? _transferTo; // a colleague is free: the call moves once this agent's last sentence has played
  DateTime? _transferAskedAt;
  bool _transferTurnDone = false;
  bool _ambienceOn = false;
  bool _transferred = false; // this session took the call over from a colleague
  final List<Map<String, dynamic>> _usage = [];
  LiveCaptionFeed? _liveFeed; // a team call: the owner follows the captions live in Admin

  bool get isLive => phase.value == CallPhase.live || phase.value == CallPhase.connecting || phase.value == CallPhase.ringing;

  /// Starts a call; returns the controller (also kept in AssistantController.activeCall until it ends).
  static AssistantCallController begin(AssistantAgent agent, {String? incomingCallId, bool handsFree = false}) {
    final existing = AssistantController.to.activeCall.value;
    if (existing != null && existing.isLive) return existing;
    final c = AssistantCallController(agent, incomingCallId: incomingCallId, handsFree: handsFree);
    AssistantController.to.activeCall.value = c;
    c._start();
    return c;
  }

  Future<void> _start() async {
    try {
      // Anything a previous call could not upload goes now.
      unawaited(AssistantCallRecordings.retryPending());
      final probe = AudioRecorder();
      final bool allowed;
      try {
        allowed = await probe.hasPermission();
      } finally {
        unawaited(probe.dispose()); // was leaked on every call
      }
      if (!allowed) return _fail('sa_mic_denied'.tr);

      // The audio unit opens first so the ringback plays through the same echo-cancelled output as the agent.
      await CallAudio.start(speaker: speaker.value, notificationTitle: 'sa_call_notification'.tr, notificationText: agent.name);
      if (_closing) {
        await CallAudio.stop();
        return;
      }
      _audioOn = true;
      _audioSub = CallAudio.events.listen(_onNative, onError: (Object e) => _trace('[assistant] audio: $e'));
      if (isIncoming) {
        // the customer already answered a ring: pick up as soon as the line is ready
        _ringsDone = true;
      } else {
        _startRinging();
      }
      await _connect(); // in parallel with the rings
    } catch (e) {
      _trace('[assistant] call start failed: $e');
      _fail('sa_call_failed'.tr);
    }
  }

  /// POST /assistant/sessions → WebSocket → setup. setupComplete (in _onFrame) + the minimum rings = pick-up.
  Future<void> _connect({String? transferFrom}) async {
    final AssistantResult<AssistantSessionStart> res;
    if (isIncoming) {
      res = await AssistantApi.answerCall(incomingCallId!);
    } else {
      final pos = await AssistantController.position();
      res = await AssistantApi.start(agentId: agent.id, mode: 'call', latitude: pos.lat, longitude: pos.lng, transferFrom: transferFrom);
    }
    if (!res.ok) return _fail(res.message ?? _reasonText(res.reason));
    return _openSession(res.data!, transferred: transferFrom != null);
  }

  /// The session's socket: setup, then the pick-up once setupComplete (and the rings) are in.
  Future<void> _openSession(AssistantSessionStart s, {bool transferred = false}) async {
    if (_closing) {
      unawaited(isIncoming ? AssistantApi.endCall(s.sessionId, seconds: 0) : AssistantApi.end(s.sessionId, seconds: 0));
      return;
    }
    if (!s.call!.secure) {
      // the token and the customer's voice never go over an unencrypted socket
      unawaited(isIncoming ? AssistantApi.endCall(s.sessionId, seconds: 0) : AssistantApi.end(s.sessionId, seconds: 0));
      return _fail('sa_call_failed'.tr);
    }
    _sessionId = s.sessionId;
    _greeting = s.greeting;
    if (isIncoming) {
      _liveFeed = LiveCaptionFeed(
          send: (lines) => AssistantApi.liveCaptions(s.sessionId, lines), every: LiveCaptionFeed.everyFor(post: s.livePost, everyMs: s.liveEveryMs));
      _startHeartbeat(s.sessionId);
      if (s.ringtone != null) unawaited(TeamRingNative.prepareRingtone(s.ringtone!)); // ready for the next ring
    }
    if (s.shouldRecord(teamCall: isIncoming)) unawaited(_startRecording(s.sessionId));
    final call = s.call!;
    // after a transfer the colleague's own allowance counts from now
    maxSeconds.value = transferred ? seconds.value + call.maxSeconds : call.maxSeconds;

    final ws = WebSocketChannel.connect(call.uri);
    _ws = ws;
    await ws.ready.timeout(const Duration(seconds: 12));
    if (_closing) return;
    _wsSub = ws.stream.listen(
      _onFrame,
      onError: (Object e) {
        _trace('[assistant] socket error: $e');
        if (!_closing && identical(_ws, ws)) _finish(error: 'sa_call_dropped'.tr);
      },
      onDone: () {
        // the old agent's socket closing during a transfer is not the call ending
        if (!_closing && identical(_ws, ws)) {
          final reason = ws.closeReason;
          _finish(error: (ws.closeCode == null || ws.closeCode == 1000) ? null : (reason?.isNotEmpty == true ? reason : 'sa_call_dropped'.tr));
        }
      },
    );
    ws.sink.add(liveSetupMessage(call.setup));
    _setupTimeout = Timer(const Duration(seconds: 15), () {
      if (!_setupDone && !_closing) _fail('sa_call_failed'.tr);
    });
  }

  /// v3 (SPEC As built A1): every [CallTuning.heartbeatEvery] while the team call is on, POST …/heartbeat. The server
  /// ends an answered call that stopped beating for 30 s (the stuck «عنده مكالمة توا» of the owner's first test); when it
  /// answers `call_over` (ended from Admin, swept) this phone hangs up too. Offline / an older API: keep going.
  void _startHeartbeat(String callId) {
    _heartbeat?.cancel();
    Future<void> beat() async {
      if (_closing) return;
      final goOn = await AssistantApi.heartbeat(callId);
      if (goOn == false && !_closing && _sessionId == callId) {
        _trace('[assistant] heartbeat: the server says the call is over');
        _finish();
      }
    }

    unawaited(beat());
    _heartbeat = Timer.periodic(CallTuning.heartbeatEvery, (_) => beat());
  }

  /// Team calls v2: every call is recorded (a team call when the answer says `record: true`, a call the customer
  /// started unless the server says `record: false`). The native unit records both voices from now on (before the
  /// pick-up, so the whole conversation is in it): the mic after the echo canceller + the agent's played PCM, never the
  /// loudspeaker picked up again. A failure only means no recording.
  Future<void> _startRecording(String callId) async {
    try {
      final path = await AssistantCallRecordings.pathFor(callId);
      if (_closing || _sessionId != callId) return;
      final at = DateTime.now();
      final on = await CallAudio.startRecording(path);
      if (on) {
        _recordingId = callId;
        _recordingStartedAt = at;
      }
      recording.value = on;
      if (on && muted.value) unawaited(CallAudio.setMuted(true));
      _trace('[assistant] recording ${on ? 'on' : 'failed to start'}');
    } catch (e) {
      _trace('[assistant] recording start: $e');
    }
  }

  String get _recordingKind => isIncoming ? RecordingKind.call : RecordingKind.session;

  /// After the call's (or this agent's) /end: the file goes to the upload queue — or away when the line never picked
  /// up (nothing was said, the server has no call to attach it to).
  static Future<void> _submitRecording(String id, String? path, String kind,
      {required bool pickedUp, DateTime? startedAt, DateTime? stoppedAt}) async {
    if (path == null) return;
    if (!pickedUp) {
      try {
        await File(path).delete();
      } catch (_) {}
      return;
    }
    final secs = startedAt != null && stoppedAt != null ? stoppedAt.difference(startedAt).inSeconds : null;
    await AssistantCallRecordings.submit(id, path, kind: kind, startedAt: startedAt, seconds: secs);
  }

  // ---------- ringback (2 short rings) + pick-up ----------

  /// The ring and the pick-up are made in code (call_quality.dart), once per app run: nothing to load, never late.
  static final Uint8List _ringTone = ringbackTone();
  static final Uint8List _pickupClick = pickupClick();

  /// A bundled sound as 24 kHz speaker PCM (resampled if the file was made at another rate).
  static Future<Uint8List?> _sound(String name) async {
    try {
      final data = await rootBundle.load('assets/sounds/$name');
      return speakerPcm(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } catch (e) {
      _trace('[assistant] sound $name: $e');
      return null;
    }
  }

  /// The rings loop natively (one ring + its pause, [ringLoop]) from the first one, so the audio route change at the
  /// start of a call can't swallow them (owner, build 36: «الرنين في البداية ما اشتغلش»); the timers only drive the
  /// screen and the pick-up ([RingPlan]: 2 short rings, owner 2026-11-29). Where there is no native loop, each ring is
  /// played on its own.
  void _startRinging() {
    final tapped = DateTime.now();
    var rang = 0;
    Future<void> ring() async {
      if (_closing || _pickedUp) return;
      if (phase.value == CallPhase.connecting) phase.value = CallPhase.ringing;
      if (rang == 0) _ringLooping = await CallAudio.startRing(ringLoop(_ringTone));
      if (_closing || _pickedUp) {
        if (_ringLooping) unawaited(CallAudio.stopRing()); // stopped meanwhile
        return;
      }
      if (!_ringLooping) unawaited(CallAudio.play(_ringTone).catchError((Object e) => _trace('[assistant] ring: $e')));
      rang++;
      _rangOnce = true;
      // Keep ringing (up to the setup timeout) if the line is not ready after the planned rings.
      _ringTimer = Timer(RingPlan.period, ring);
    }

    _ringTimer = Timer(RingPlan.firstRingAfter, ring);
    Timer(_ring.minimumDone - DateTime.now().difference(tapped), () {
      _ringsDone = true;
      _trace('[assistant] rings done ($rang, ${_ringLooping ? 'native loop' : 'one by one'})');
      _maybePickUp();
    });
  }

  /// «Call ended» ([endTone]: three soft falling notes) when the call ends (either side), through the call audio before
  /// it stops. Only when the line had connected or was ringing; never on a call that failed before any sound.
  Future<void> _playHangupTone() async {
    if (!_audioOn || (!_pickedUp && !_rangOnce)) return;
    try {
      final tone = endTone();
      await CallAudio.flush(); // what is still queued of the agent was cut by the hang-up
      await CallAudio.play(tone);
      await Future.delayed(Duration(milliseconds: (pcm16Seconds(tone.length, kSpeakerSampleRate) * 1000).round() + 150));
    } catch (_) {}
  }

  /// The call moves to the colleague. The colleague's session is asked for FIRST: a refusal (409 transfer_expired/used…)
  /// or no network leaves this agent on the line, told so by a system note. Accepted → this Live session ends (no
  /// hang-up tone: a short transfer tone), the old session gets its /end with the transcript, it rings once and the
  /// colleague (name, photo) picks up on the same call screen with the server's greeting as its first turn.
  Future<void> _doTransfer() async {
    final move = _transferTo, old = _sessionId;
    if (move == null || old == null || _closing || transferring.value) return;
    _transferTo = null;
    _transferAskedAt = null;
    transferring.value = true;
    final next = move.agentFrom(AssistantController.to.config.value.team);
    final pos = await AssistantController.position();
    final res = await AssistantApi.start(
        agentId: next.id, mode: 'call', latitude: pos.lat, longitude: pos.lng, transferFrom: move.fromSessionId ?? old);
    if (_closing) {
      if (res.ok) unawaited(AssistantApi.end(res.data!.sessionId, seconds: 0));
      return;
    }
    if (!res.ok || res.data?.call == null) {
      transferring.value = false;
      _trace('[assistant] transfer refused: ${res.status} ${res.reason}');
      final why = isTransferRefusal(res.reason) ? res.reason! : 'network';
      _send(liveClientText('(معلومة من النظام مش من الزبون: التحويل لـ${next.name} ما نجحش ($why). '
          'قول للزبون بلطف إنك باقي معاه وكمّل معاه انت.)'));
      return;
    }
    _ready = false;
    // The first agent's part of the recording is its own file, uploaded to its own session after its /end.
    final oldRecordingId = _recordingId, kind = _recordingKind, recStart = _recordingStartedAt;
    final usage = List.of(_usage), transcript = _log.toTranscript(zero: recStart), secs = seconds.value;
    final oldRecording = oldRecordingId == null ? null : await CallAudio.stopRecording();
    final recStop = DateTime.now();
    _recordingId = null;
    _recordingStartedAt = null;
    recording.value = false;
    final oldWs = _ws, oldSub = _wsSub;
    _ws = null;
    _wsSub = null;
    _setupTimeout?.cancel();
    try {
      await oldWs?.sink.close(1000);
    } catch (_) {}
    await oldSub?.cancel();
    _clock.clear();
    agentSpeaking.value = false;
    try {
      await CallAudio.flush();
      await CallAudio.play(transferTone());
    } catch (_) {}
    unawaited(() async {
      await AssistantApi.end(old, seconds: secs, usage: usage, transcript: transcript);
      await _submitRecording(oldRecordingId ?? old, oldRecording, kind, pickedUp: true, startedAt: recStart, stoppedAt: recStop);
    }());
    _usage.clear();
    _log = CaptionLog();
    captions.clear();
    currentAgent.value = res.data!.agent ?? next;
    _transferred = true;
    _sessionId = null;
    _greeting = null;
    _setupDone = false;
    _pickedUp = false;
    _ringsDone = false;
    _agentGreeted = false;
    _agentTurnOpen = false;
    _endAskedAt = null;
    _silence = SilenceWatch();
    phase.value = CallPhase.ringing;
    await Future.delayed(Duration(milliseconds: (pcm16Seconds(transferTone().length, kSpeakerSampleRate) * 1000).round() + 150));
    if (_closing) return;
    try {
      await _openSession(res.data!, transferred: true);
    } catch (e) {
      _trace('[assistant] transfer socket failed: $e');
      return _fail('sa_transfer_failed'.tr);
    }
    if (_closing) return;
    // one ring, then the colleague picks up
    if (!_closing) {
      unawaited(CallAudio.play(_ringTone).catchError((Object _) {}));
      await Future.delayed(RingPlan.tone + const Duration(milliseconds: 400));
    }
    _ringsDone = true;
    transferring.value = false;
    _maybePickUp();
  }

  void _stopRinging() {
    _ringTimer?.cancel();
    _ringTimer = null;
    if (_ringLooping) {
      _ringLooping = false;
      unawaited(CallAudio.stopRing());
    }
  }

  /// Both the minimum rings and setupComplete: click, connected state, timer, ambience — and only then the greeting,
  /// so the agent speaks first right after the pick-up.
  Future<void> _maybePickUp() async {
    if (!_ringsDone || !_setupDone || _pickedUp || _closing) return;
    _pickedUp = true;
    _setupTimeout?.cancel();
    _stopRinging();
    await CallAudio.flush(); // cut a ring that is still sounding
    // «like a landline being picked up» (owner, 2026-11-29), then the agent's voice
    await CallAudio.play(_pickupClick);
    await Future.delayed(CallTuning.pickupToVoice);
    if (_closing) return;
    phase.value = CallPhase.live;
    _startedAt ??= DateTime.now(); // a transfer keeps the call's own clock
    _tick ??= Timer.periodic(const Duration(milliseconds: 250), (_) => _onTick());
    _send(liveClientText(_greeting ??
        (_transferred
            ? '(معلومة من النظام مش من الزبون: زميلك حوّل لك الزبون توا في نفس المكالمة. سلّم عليه باسمك وكمّل معاه من وين وصلوا.)'
            : '(معلومة من النظام مش من الزبون: الزبون فتح المكالمة توا من تطبيق أطلب. سلّم عليه بلطف باسمك واسأله توصيل ولا استلام.)')));
    _ready = true;
    if (!isIncoming && !_ambienceOn) unawaited(_startAmbience());
  }

  Future<void> _startAmbience() async {
    final loop = await _sound('assistant_ambience.wav'); // 8 kHz file, resampled to 24 kHz
    if (loop == null || _closing) return;
    try {
      await CallAudio.setAmbience(loop, math.pow(10, kAmbienceDb / 20).toDouble());
      _ambienceOn = true;
    } catch (_) {}
  }

  String _reasonText(String? reason) {
    switch (reason) {
      case 'daily_limit':
      case 'limit':
      case 'caps':
      case 'too_many':
        return 'sa_limit_reached'.tr;
      case 'not_allowed':
      case 'disabled':
        return 'sa_not_available'.tr;
      case 'network':
        return 'sa_no_internet'.tr;
      default:
        return 'sa_call_failed'.tr;
    }
  }

  void _onTick() {
    if (_startedAt == null || _closing) return;
    final now = DateTime.now();
    final s = now.difference(_startedAt!).inSeconds;
    if (s != seconds.value) seconds.value = s;
    final speaking = _clock.isPlaying(now);
    if (speaking != agentSpeaking.value) agentSpeaking.value = speaking;
    if (transferring.value) return;
    _liveFeed?.tick(_log.lines, zero: _recordingStartedAt ?? _startedAt);
    if (s >= maxSeconds.value) {
      hangUp();
      return;
    }
    // A colleague takes over once this agent's last sentence has played (10 s at the latest).
    final moveAsked = _transferAskedAt;
    if (_transferTo != null && moveAsked != null) {
      final heard = _transferTurnDone && !_clock.isPlaying(now, tail: const Duration(milliseconds: 500));
      if (heard || now.difference(moveAsked) > const Duration(seconds: 10)) {
        unawaited(_doTransfer());
        return;
      }
    }
    // After the goodbye (end_call): hang up once its last words have played, or 10 s after end_call at the latest.
    final asked = _endAskedAt;
    if (asked != null) {
      final heard = _endTurnDone && !_clock.isPlaying(now, tail: const Duration(milliseconds: 500));
      if (heard || now.difference(asked) > const Duration(seconds: 10)) {
        hangUp();
        return;
      }
    }
    _checkSilence(now);
  }

  /// [SilenceWatch]: «ألو، انت معايا؟» after 12 s of silence, a goodbye after 10 s more, then the phone hangs up.
  /// Never during a handoff, a goodbye or the hang-up; a team call only counts once it is picked up (phase live).
  void _checkSilence(DateTime now) {
    if (phase.value != CallPhase.live || !_ready) return;
    final busy = !_agentGreeted || _agentTurnOpen || _toolsRunning > 0 || _clock.isPlaying(now, tail: const Duration(milliseconds: 300));
    final blocked = _handoffPending || handingOff.value || _endAskedAt != null || _audioInterrupted || _transferTo != null || transferring.value;
    switch (_silence.check(now, agentBusy: busy, blocked: blocked)) {
      case SilenceAction.nudge1:
        _trace('[assistant] silence: nudge 1');
        _send(liveClientText(SilenceWatch.nudge1Text));
      case SilenceAction.nudge2:
        _trace('[assistant] silence: nudge 2');
        _send(liveClientText(SilenceWatch.nudge2Text));
      case SilenceAction.hangUp:
        _trace('[assistant] silence: hanging up');
        hangUp();
      case SilenceAction.none:
        break;
    }
  }

  void _onNative(dynamic e) {
    if (e is Uint8List) {
      if (!_ready || muted.value || _closing) return;
      final now = DateTime.now();
      // The echo lasts a little after the agent's voice ends (longer on the loudspeaker).
      final audible = _clock.isAudible(now, tail: _gate.speaker ? CallTuning.echoTailSpeaker : CallTuning.echoTailEarpiece);
      // Real speech while the agent is quiet (a few loud frames in a row) restarts the silence watch.
      if (!audible && pcm16Rms(e) >= _speechRms) {
        if (++_loudFrames >= _speechFrames) _silence.customerSpoke(now);
      } else {
        _loudFrames = 0;
      }
      // While the agent is audible: the adaptive echo gate (silence unless the customer is clearly louder than the
      // echo), and NEVER the boost (it would lift the residual echo). While it is quiet: every frame, a quiet voice
      // lifted by MicBoost.
      final out = _gate.process(e, agentAudible: audible, agentLevel: _clock.levelAt(now, window: CallTuning.agentLevelWindow), now: now);
      for (final f in out) {
        _send(liveAudioMessage(audible ? f : _boost.apply(f)));
      }
    } else if (e is Map) {
      switch (e['type']) {
        case 'interrupted': // another call / Siri took the audio: the customer can't be heard, so no silence nudges
          _audioInterrupted = true;
        case 'resumed':
          _audioInterrupted = false;
        case 'route':
          // the real output now (a headset / Bluetooth wins over the loudspeaker): the gate follows the echo path
          if (e['speaker'] is bool) _gate.speaker = e['speaker'] as bool;
          if (e['earpiece'] is bool) atEarpiece.value = e['earpiece'] as bool;
        case 'error':
          _trace('[assistant] native audio error: ${e['message']}');
      }
    }
  }

  void _send(String msg) {
    try {
      _ws?.sink.add(msg);
    } catch (_) {}
  }

  void _onFrame(dynamic frame) {
    final e = parseLiveFrame(frame);
    if (e == null) return;
    if (e.setupComplete) {
      _setupDone = true;
      _maybePickUp();
    }
    if (e.interrupted) {
      // The customer spoke over the agent; after a goodbye, that means the call goes on.
      _endAskedAt = null;
      _endTurnDone = false;
      _agentTurnOpen = false;
      _silence.customerSpoke(DateTime.now());
      _clock.clear();
      agentSpeaking.value = false;
      CallAudio.flush();
    }
    if (e.inputText != null) {
      if (e.inputText!.trim().isNotEmpty) _silence.customerSpoke(DateTime.now());
      _caption('user', e.inputText!);
    }
    if (e.outputText != null) {
      _agentTurnOpen = true;
      _caption('agent', e.outputText!);
    }
    for (final chunk in e.audio) {
      if (_closing) break;
      _clock.add(chunk.length, DateTime.now(), level: pcm16Rms(chunk));
      _agentTurnOpen = true;
      agentSpeaking.value = true;
      CallAudio.play(chunk);
    }
    if (e.turnComplete) {
      _log.closeTurn();
      _agentTurnOpen = false;
      _agentGreeted = true;
      if (_endAskedAt != null) _endTurnDone = true;
      if (_transferTo != null) _transferTurnDone = true;
      if (_handoffPending && _confirmSpoken) _scheduleHandoff(const Duration(milliseconds: 400));
    }
    if (e.toolCalls.isNotEmpty) _runTools(e.toolCalls);
    if (e.usage != null) _usage.add(e.usage!);
    if (e.error != null) _trace('[assistant] server error: ${e.error}');
  }

  void _caption(String role, String text) {
    _log.add(role, text);
    if (_handoffPending && role == 'agent') _confirmSpoken = true;
    captions.assignAll(_log.lines.length > 6 ? _log.lines.sublist(_log.lines.length - 6) : _log.lines);
  }

  Future<void> _runTools(List<LiveToolCall> calls) async {
    final id = _sessionId;
    if (id == null) return;
    _toolsRunning++;
    final List<Map<String, dynamic>> results;
    try {
      results = await Future.wait(calls.map((c) {
        // end_call is the phone's own (FaceCar 04d7121): no server round trip before the line can close.
        if (c.name == 'end_call') return Future.value(<String, dynamic>{'ok': true, 'hangup': true});
        // recharge_card too: the phone opens its dialer / copies the code for the card bought in this call
        if (c.name == 'recharge_card') return CallCardRecharge.run(_cardSaleId);
        return isIncoming ? AssistantApi.callTool(id, c.name, c.args) : AssistantApi.tool(id, c.name, c.args);
      }));
    } finally {
      _toolsRunning--;
    }
    if (_closing) return;
    final responses = <Map<String, dynamic>>[];
    for (var i = 0; i < calls.length; i++) {
      final r = results[i];
      _log.addTool(calls[i].name, calls[i].args, r['ok'] != false);
      final newCart = AssistantCart.fromAny(r);
      if (newCart != null) cart.value = newCart;
      // transfer_to: a free colleague takes the call (busy → nothing here: the agent keeps talking)
      final move = isIncoming ? null : toolResultTransfer(calls[i].name, r);
      if (move != null && move.agentId != agent.id && !_handoffPending && _endAskedAt == null) {
        _transferTo = move;
        _transferAskedAt = DateTime.now();
        _transferTurnDone = false;
      }
      if (toolResultHangsUp(r) && !_handoffPending) {
        // the agent said goodbye: hang up when its last sentence has played (see _onTick; 10 s at the latest)
        _endAskedAt = DateTime.now();
        _endTurnDone = false;
      }
      final booked = toolResultRentalBooking(calls[i].name, r);
      if (booked != null) _rentalBookingId = booked;
      final sale = toolResultCardSale(calls[i].name, r);
      if (sale != null) _cardSaleId = sale;
      // show_on_screen: the photos appear at once (an old server sends no display: nothing changes)
      final shown = CallDisplay.fromToolResult(r);
      if (shown != null) display.value = shown;
      if (toolResultConfirmsHandoff(calls[i].name, r)) {
        _handoffPending = true;
        handingOff.value = true;
        // Let the agent say its one closing sentence; never wait more than 9 s.
        _scheduleHandoff(const Duration(seconds: 9));
      }
      // the model never hears a card number, PIN or USSD code (the app keeps them; the card is in «كروتي»)
      // and never the image URLs either: a short note of what is on the screen instead
      responses.add(liveFunctionResponse(calls[i], withoutDisplay(modelSafeToolResult(r), shown)));
    }
    _send(liveToolResponse(responses));
  }

  void _scheduleHandoff(Duration after) {
    _handoffTimer?.cancel();
    _handoffTimer = Timer(after, () {
      if (!_closing) hangUp(handoff: true);
    });
  }

  void toggleMute() {
    muted.value = !muted.value;
    if (muted.value) _send(liveAudioStreamEnd());
    if (recording.value) unawaited(CallAudio.setMuted(muted.value)); // muted = silence in the recording too
  }

  /// The CallKit mute button (iOS): follow it when it differs from the screen's.
  void setMuted(bool on) {
    if (muted.value != on) toggleMute();
  }

  Future<void> toggleSpeaker() async {
    speaker.value = !speaker.value;
    _gate.speaker = speaker.value; // at once; the native route report confirms (a headset keeps it off)
    if (speaker.value) atEarpiece.value = false;
    try {
      await CallAudio.setSpeaker(speaker.value);
    } catch (_) {}
  }

  void _fail(String message) {
    error.value = message;
    _finish(error: message);
  }

  /// Hang up (customer, time limit, or after a confirmed cart with [handoff]).
  Future<void> hangUp({bool handoff = false}) => _finish(handoff: handoff || _handoffPending);

  Future<void> _finish({String? error, bool handoff = false}) async {
    if (_closing) return;
    _closing = true;
    _ready = false;
    _liveFeed?.stop();
    if (error != null) this.error.value = error;
    phase.value = CallPhase.ending;
    _stopRinging();
    _setupTimeout?.cancel();
    _tick?.cancel();
    _heartbeat?.cancel();
    _handoffTimer?.cancel();
    _clock.clear();
    agentSpeaking.value = false;
    try {
      await _ws?.sink.close(1000);
    } catch (_) {}
    await _wsSub?.cancel();
    await _audioSub?.cancel();
    try {
      await CallAudio.stopAmbience();
    } catch (_) {}
    await _playHangupTone();
    final recordedPath = await CallAudio.stop();
    // the CallKit call (iOS) / the lock-screen window (Android) of an answered team call ends with it
    if (isIncoming) {
      unawaited(TeamRingNative.end(incomingCallId!));
      unawaited(TeamRingNative.showOverLockScreen(false));
    }
    final recStop = DateTime.now();
    // this agent's line was picked up (after a transfer: the colleague's, not only the first agent's)
    final recordedId = _recordingId, kind = _recordingKind, pickedUp = _pickedUp, recStart = _recordingStartedAt;
    _recordingId = null;
    _recordingStartedAt = null;
    recording.value = false;
    phase.value = error != null && _startedAt == null ? CallPhase.failed : CallPhase.ended;
    final ac = AssistantController.to;
    if (identical(ac.activeCall.value, this)) ac.activeCall.value = null;
    final id = _sessionId;
    if (id == null) unawaited(_submitRecording('', recordedPath, kind, pickedUp: false)); // no session: nothing to attach it to
    if (id != null) {
      final secs = _startedAt == null ? 0 : DateTime.now().difference(_startedAt!).inSeconds;
      final usage = List.of(_usage), transcript = _log.toTranscript(zero: recordedPath != null ? recStart : null);
      unawaited(() async {
        if (isIncoming) {
          await AssistantApi.endCall(id, seconds: secs, usage: usage, transcript: transcript);
        } else {
          await AssistantApi.end(id, seconds: secs, usage: usage, transcript: transcript);
        }
        // The recording goes up after /end (the server attaches it to the ended call); retried later if it fails.
        await _submitRecording(recordedId ?? id, recordedPath, kind, pickedUp: pickedUp, startedAt: recStart, stoppedAt: recStop);
      }());
      if (handoff) {
        dismiss.value = true;
        await Future.delayed(const Duration(milliseconds: 350));
        await AssistantHandoffRunner.run(id);
      } else if (_rentalBookingId != null) {
        dismiss.value = true;
        await Future.delayed(const Duration(milliseconds: 350));
        await AssistantRentalHandoff.open(_rentalBookingId!);
      } else if (_cardSaleId != null) {
        // a card bought by voice: its page («اشحن الآن») opens after the call; it is in «كروتي» too
        dismiss.value = true;
        await Future.delayed(const Duration(milliseconds: 350));
        await openBoughtCard(_cardSaleId!);
      }
    }
  }
}
