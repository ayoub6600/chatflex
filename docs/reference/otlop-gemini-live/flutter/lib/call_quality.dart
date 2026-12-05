import 'dart:math' as math;
import 'dart:typed_data';

import 'package:customer/app/support_assistant/live_protocol.dart';

// «كلّم الفريق», round 4 (owner, 2026-11-29: the agent says «أهلا…», hears its own voice through the mic, thinks the
// customer answered and stops). Ported from Goal Master's call_quality.dart (adaptive echo gate), adapted to Otlop.
// Pure Dart (no Flutter), unit-tested.

/// Every number that shapes how the call sounds and how the echo is kept out, in ONE place. Tune here, nothing else.
class CallTuning {
  CallTuning._();

  // ---- route
  /// A call starts on the EARPIECE, like a phone call (the loudspeaker sends much more of the agent back into the mic);
  /// the screen turns off at the ear (proximity, native) and «السماعة» is one tap away.
  static const bool startOnSpeaker = false;

  // ---- team calls v3
  /// An answered team call tells the server this often that the phone is still in it (server ends it after 30 s silence).
  static const Duration heartbeatEvery = Duration(seconds: 10);

  // ---- adaptive echo gate (only while the agent's voice is audible; see [AdaptiveEchoGate])
  /// A mic frame passes over the agent only when it is this many times louder than the echo expected right now.
  static const double gateKSpeaker = 3.0;
  static const double gateKEarpiece = 2.0;

  /// Nothing passes below this raw RMS while the agent talks (1.0 = full scale).
  static const double gateFloorSpeaker = 0.035;
  static const double gateFloorEarpiece = 0.014;

  /// Cautious starting estimates (the native echo canceller needs a second or two to converge, exactly when the agent
  /// greets): residual echo RMS, and residual echo / playback level, plus the ceiling the coupling may learn up to.
  static const double priorEchoSpeaker = 0.012;
  static const double priorEchoEarpiece = 0.004;
  static const double priorCouplingSpeaker = 0.3;
  static const double priorCouplingEarpiece = 0.08;
  static const double maxCouplingSpeaker = 0.8;
  static const double maxCouplingEarpiece = 0.3;

  /// Once the customer's voice opened the gate, the words between syllables keep it open this long.
  static const Duration gateHangover = Duration(milliseconds: 300);

  /// Open this long while the agent still plays (Gemini did not stop for it) = it was echo after all: learn and close.
  static const Duration gateSelfCorrectAfter = Duration(milliseconds: 1800);

  /// The agent's echo lasts a little after its voice ends (speaker and room latency): the gate stays on this long.
  static const Duration echoTailSpeaker = Duration(milliseconds: 350);
  static const Duration echoTailEarpiece = Duration(milliseconds: 200);

  /// The agent's playback level is the loudest chunk heard in this window (the echo now comes from what played then).
  static const Duration agentLevelWindow = Duration(milliseconds: 250);

  // ---- mic boost (MicBoost): applied ONLY while the agent is quiet (it would lift the residual echo 4×)
  static const double boostTarget = 0.12;
  static const double boostMaxGain = 4.0;
  static const double boostFloor = 0.006;

  // ---- ringback (customer → team): a normal phone ring, short. 425 Hz is the tone Libyan and most Arab / European
  // networks ring with; a little 2nd/3rd harmonic keeps it audible on a phone loudspeaker without making it buzzy.
  static const List<(double hz, double amp)> ringPartials = [(425, 1.0), (850, 0.2), (1275, 0.05)];
  static const Duration ringOn = Duration(milliseconds: 1000);
  static const Duration ringPeriod = Duration(milliseconds: 3000); // 1 s ring + 2 s pause (the network's is 4 s)
  static const Duration ringFirstAfter = Duration(milliseconds: 400); // «جاري الاتصال…» before the first ring
  static const int rings = 2; // pick-up ≈ 4.7 s after the tap (if the line is ready; else it keeps ringing)
  static const double ringPeak = 0.45; // ≈ −7 dBFS
  static const Duration ringEdge = Duration(milliseconds: 25); // smooth on/off: no click

  // ---- pick-up: a landline handset lifted off its cradle
  static const double pickupPeak = 0.5; // ≈ −6 dBFS
  static const Duration pickupToVoice = Duration(milliseconds: 260); // the click, then the greeting is asked for
}

/// The second line of defence against the agent hearing itself, after the native echo canceller (iOS VoiceProcessingIO,
/// Android VOICE_COMMUNICATION + AcousticEchoCanceler). The canceller leaves a residual echo, much louder on the
/// loudspeaker; the old fixed 0.02 gate let it through and the boost then lifted it 4×, so Gemini heard the agent's own
/// «أهلا» as the customer and cut itself off.
///
/// While the agent is audible, every mic frame is compared with the echo expected right now:
///   expected = max(running echo RMS, coupling × the agent's current playback level)
/// learned from the frames that are echo (the agent talks, the customer is quiet). A frame goes out only when it is
/// clearly the customer: RMS > max(floor, k × expected) (k = [CallTuning.gateKSpeaker] / [CallTuning.gateKEarpiece]),
/// on two frames in a row (a click or a bump is not a voice); the first of the two is held back and sent with the
/// second, so no syllable is lost. Once open, a short hangover keeps the words between syllables. Everything else
/// becomes silence of the same length (the stream stays continuous for Gemini's voice detection). While the agent is
/// quiet every frame passes untouched.
///
/// Barge-in stays real: a customer clearly louder than the echo opens the gate and Gemini stops (`interrupted`).
/// Safety net: if the gate stays open [CallTuning.gateSelfCorrectAfter] while the agent still plays, it was echo: the
/// coupling jumps to what was measured and the gate closes.
class AdaptiveEchoGate {
  AdaptiveEchoGate({bool speaker = CallTuning.startOnSpeaker}) : _speaker = speaker {
    _reset();
  }

  bool _speaker;
  double _echo = 0;
  double _coupling = 0;
  double _maxCoupling = 0;
  Uint8List? _held;
  DateTime? _openSince;
  DateTime? _lastLoud;

  /// The voice comes out of the loudspeaker (stricter) or the earpiece / a headset.
  bool get speaker => _speaker;

  set speaker(bool on) {
    if (on == _speaker) return;
    _speaker = on;
    _reset(); // another echo path: start again from the cautious priors
  }

  double get k => _speaker ? CallTuning.gateKSpeaker : CallTuning.gateKEarpiece;

  double get floor => _speaker ? CallTuning.gateFloorSpeaker : CallTuning.gateFloorEarpiece;

  double get echoEstimate => _echo;

  double get coupling => _coupling;

  /// True while frames pass as the customer's voice over the agent's.
  bool get open => _openSince != null;

  void _reset() {
    _echo = _speaker ? CallTuning.priorEchoSpeaker : CallTuning.priorEchoEarpiece;
    _coupling = _speaker ? CallTuning.priorCouplingSpeaker : CallTuning.priorCouplingEarpiece;
    _maxCoupling = _speaker ? CallTuning.maxCouplingSpeaker : CallTuning.maxCouplingEarpiece;
    _held = null;
    _openSince = null;
    _lastLoud = null;
  }

  /// The level a frame must beat while the agent plays at [agentLevel].
  double threshold(double agentLevel) => math.max(floor, k * math.max(_echo, _coupling * agentLevel));

  /// The frames to send for [frame]: none (held back), one, or two (the held frame + this one, a confirmed voice).
  List<Uint8List> process(Uint8List frame, {required bool agentAudible, required double agentLevel, required DateTime now}) {
    if (!agentAudible) {
      final held = _held;
      _held = null;
      _openSince = null;
      _lastLoud = null;
      return [if (held != null) held, frame];
    }
    final rms = pcm16Rms(frame);
    final loud = rms > threshold(agentLevel);
    if (_openSince != null) {
      if (loud) _lastLoud = now;
      if (now.difference(_openSince!) >= CallTuning.gateSelfCorrectAfter) {
        // open this long and the agent still plays: Gemini did not take it as a barge-in, so it was the echo
        if (agentLevel > 0.005) _coupling = math.min(_maxCoupling, math.max(_coupling, rms / agentLevel * 1.1));
        _echo = math.max(_echo, rms * 0.9);
        _openSince = null;
        _lastLoud = null;
        return [Uint8List(frame.length)];
      }
      if (loud || now.difference(_lastLoud ?? now) < CallTuning.gateHangover) return [frame];
      _openSince = null;
      _lastLoud = null;
      _learn(rms, agentLevel);
      return [Uint8List(frame.length)];
    }
    if (loud) {
      final held = _held;
      if (held == null) {
        _held = frame;
        return const [];
      }
      _held = null; // two loud frames in a row: that is the customer, both go out
      _openSince = now;
      _lastLoud = now;
      return [held, frame];
    }
    final held = _held;
    _held = null;
    _learn(rms, agentLevel);
    return [if (held != null) Uint8List(held.length), Uint8List(frame.length)];
  }

  /// A frame that is echo: the estimates follow it (up quickly, down slowly).
  void _learn(double rms, double agentLevel) {
    _echo += (rms - _echo) * (rms > _echo ? 0.25 : 0.06);
    if (agentLevel > 0.01) {
      final ratio = math.min(_maxCoupling, rms / agentLevel);
      _coupling += (ratio - _coupling) * (ratio > _coupling ? 0.15 : 0.06);
    }
  }
}

// ---------------- the call's sounds, made in code (no recordings, no third-party audio) ----------------

/// ONE ring of the ringback, [CallTuning.ringOn] long, 24 kHz mono PCM16: the 425 Hz network ring tone with soft
/// harmonics ([CallTuning.ringPartials]), raised-cosine edges, peak [CallTuning.ringPeak]. The loop adds the pause.
Uint8List ringbackTone() {
  const rate = kSpeakerSampleRate;
  final n = rate * CallTuning.ringOn.inMilliseconds ~/ 1000;
  final edge = rate * CallTuning.ringEdge.inMilliseconds ~/ 1000;
  final mix = List<double>.filled(n, 0);
  var top = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / rate;
    var v = 0.0;
    for (final p in CallTuning.ringPartials) {
      v += p.$2 * math.sin(2 * math.pi * p.$1 * t);
    }
    mix[i] = v;
    if (v.abs() > top) top = v.abs();
  }
  for (var i = 0; i < n; i++) {
    final e = math.min(1.0, math.min(i, n - 1 - i) / edge);
    mix[i] = mix[i] / (top == 0 ? 1 : top) * CallTuning.ringPeak * (0.5 - 0.5 * math.cos(math.pi * e));
  }
  return floatToPcm16(mix);
}

/// A landline handset lifted off its cradle, ~0.2 s, 24 kHz mono PCM16: the hook switch's sharp «clack» (a very short
/// bright noise burst + the plastic body ringing at ~1 and ~2 kHz), the low thump of the handset leaving the cradle,
/// the switch contact bouncing once 30 ms later, then a breath of open line fading out. Deterministic (fixed seed).
Uint8List pickupClick() {
  const rate = kSpeakerSampleRate;
  final n = (0.2 * rate).round();
  final rnd = math.Random(29);
  final mix = List<double>.filled(n, 0);
  var hp = 0.0, prev = 0.0, line = 0.0;
  const bounce = 0.03;
  for (var i = 0; i < n; i++) {
    final t = i / rate;
    final w = rnd.nextDouble() * 2 - 1;
    hp = 0.6 * (hp + w - prev); // one-pole high-pass: the bright part of the click
    prev = w;
    var v = hp * math.exp(-t / 0.0025) * 0.9; // the clack
    v += 0.35 * math.sin(2 * math.pi * 1050 * t) * math.exp(-t / 0.010); // plastic body
    v += 0.22 * math.sin(2 * math.pi * 2150 * t) * math.exp(-t / 0.005);
    v += 0.45 * math.sin(2 * math.pi * 170 * t) * math.exp(-t / 0.022); // the handset leaving the cradle
    if (t >= bounce) {
      final tb = t - bounce;
      v += hp * math.exp(-tb / 0.0015) * 0.35 + 0.12 * math.sin(2 * math.pi * 1050 * tb) * math.exp(-tb / 0.006);
    }
    line += 0.08 * (w - line); // a soft low hiss: the line is open
    if (t > 0.04) v += line * 0.08 * math.exp(-(t - 0.04) / 0.06);
    mix[i] = v;
  }
  final top = mix.fold<double>(0, (m, v) => math.max(m, v.abs()));
  final fade = (0.03 * rate).round();
  for (var i = 0; i < n; i++) {
    var v = mix[i] / (top == 0 ? 1 : top) * CallTuning.pickupPeak;
    if (i < 24) v *= i / 24; // 1 ms in: the click is in the content, not a DC step
    if (i >= n - fade) v *= 0.5 + 0.5 * math.cos(math.pi * (i - (n - fade)) / fade);
    mix[i] = v;
  }
  return floatToPcm16(mix);
}
