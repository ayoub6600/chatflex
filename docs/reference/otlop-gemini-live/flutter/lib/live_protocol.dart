import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:customer/app/support_assistant/call_quality.dart';

// The Gemini Live wire protocol as proven in voice-lab/site/index.html, plus the PCM helpers of the call.
// Pure Dart (no Flutter) so it is unit-tested.

const int kMicSampleRate = 16000;
const int kSpeakerSampleRate = 24000;
const String kMicMime = 'audio/pcm;rate=16000';

class LiveToolCall {
  final String id;
  final String name;
  final Map<String, dynamic> args;

  const LiveToolCall(this.id, this.name, this.args);
}

/// Everything one server frame can carry (several fields may be set at once).
class LiveServerEvent {
  bool setupComplete = false;
  bool interrupted = false;
  bool turnComplete = false;
  bool goAway = false;
  String? inputText;
  String? outputText;
  final List<Uint8List> audio = [];
  final List<LiveToolCall> toolCalls = [];
  final List<String> cancelledToolIds = [];
  Map<String, dynamic>? usage;
  String? error;
}

/// Frames may arrive as text or as binary (UTF-8 JSON). Returns null for anything that is not a JSON object.
LiveServerEvent? parseLiveFrame(dynamic frame) {
  String text;
  if (frame is String) {
    text = frame;
  } else if (frame is List<int>) {
    try {
      text = utf8.decode(frame);
    } catch (_) {
      return null;
    }
  } else {
    return null;
  }
  dynamic m;
  try {
    m = jsonDecode(text);
  } catch (_) {
    return null;
  }
  if (m is! Map) return null;
  final e = LiveServerEvent();
  if (m.containsKey('setupComplete')) e.setupComplete = true;
  final c = m['serverContent'];
  if (c is Map) {
    if (c['interrupted'] == true) e.interrupted = true;
    if (c['turnComplete'] == true) e.turnComplete = true;
    final input = c['inputTranscription'];
    if (input is Map && input['text'] is String && (input['text'] as String).isNotEmpty) e.inputText = input['text'];
    final output = c['outputTranscription'];
    if (output is Map && output['text'] is String && (output['text'] as String).isNotEmpty) e.outputText = output['text'];
    final turn = c['modelTurn'];
    if (turn is Map && turn['parts'] is List) {
      for (final p in turn['parts']) {
        final data = p is Map && p['inlineData'] is Map ? p['inlineData']['data'] : null;
        if (data is String && data.isNotEmpty) {
          try {
            e.audio.add(base64Decode(data));
          } catch (_) {}
        }
      }
    }
  }
  final tc = m['toolCall'];
  if (tc is Map && tc['functionCalls'] is List) {
    for (final fc in tc['functionCalls']) {
      if (fc is! Map) continue;
      e.toolCalls.add(LiveToolCall(
        '${fc['id'] ?? ''}',
        '${fc['name'] ?? ''}',
        fc['args'] is Map ? Map<String, dynamic>.from(fc['args']) : <String, dynamic>{},
      ));
    }
  }
  final cancel = m['toolCallCancellation'];
  if (cancel is Map && cancel['ids'] is List) e.cancelledToolIds.addAll((cancel['ids'] as List).map((x) => '$x'));
  if (m['usageMetadata'] is Map) e.usage = Map<String, dynamic>.from(m['usageMetadata']);
  if (m.containsKey('goAway')) e.goAway = true;
  if (m['error'] is Map) e.error = '${m['error']['message'] ?? m['error']['status'] ?? 'error'}';
  return e;
}

/// First client message: the same setup the server locked into the token (model must carry the `models/` prefix).
String liveSetupMessage(Map<String, dynamic> setup) {
  final s = Map<String, dynamic>.from(setup);
  final model = '${s['model'] ?? ''}';
  if (model.isNotEmpty && !model.startsWith('models/')) s['model'] = 'models/$model';
  return jsonEncode({'setup': s});
}

String liveAudioMessage(Uint8List pcm16k) => jsonEncode({
      'realtimeInput': {
        'audio': {'data': base64Encode(pcm16k), 'mimeType': kMicMime}
      }
    });

/// Sent when the customer mutes: the server stops waiting for the end of the current utterance.
String liveAudioStreamEnd() => jsonEncode({
      'realtimeInput': {'audioStreamEnd': true}
    });

String liveToolResponse(List<Map<String, dynamic>> functionResponses) => jsonEncode({
      'toolResponse': {'functionResponses': functionResponses}
    });

Map<String, dynamic> liveFunctionResponse(LiveToolCall call, Map<String, dynamic> response) =>
    {'id': call.id, 'name': call.name, 'response': response};

/// A text turn (the system note that makes the agent greet first).
String liveClientText(String text) => jsonEncode({
      'clientContent': {
        'turns': [
          {
            'role': 'user',
            'parts': [
              {'text': text}
            ]
          }
        ],
        'turnComplete': true
      }
    });

/// Log text with the secrets of a call removed: the single-use `access_token` (and any `key`/`token` query value) that
/// dart:io puts in a failed socket's error message, and bearer tokens.
String redactSecrets(String text) => text
    .replaceAllMapped(RegExp(r'((?:access_token|token|key)=)[^&\s\x27"]+', caseSensitive: false), (m) => '${m[1]}***')
    .replaceAllMapped(RegExp(r'(Bearer\s+)[A-Za-z0-9._|~+/=-]+', caseSensitive: false), (m) => '${m[1]}***');

// ---------------- PCM16 helpers ----------------

/// Seconds of audio in [byteLength] bytes of mono PCM16 at [sampleRate].
double pcm16Seconds(int byteLength, int sampleRate) => (byteLength ~/ 2) / sampleRate;

/// Little-endian PCM16 → samples.
Int16List pcm16Samples(Uint8List bytes) {
  final n = bytes.length ~/ 2;
  final out = Int16List(n);
  final view = ByteData.sublistView(bytes);
  for (var i = 0; i < n; i++) {
    out[i] = view.getInt16(i * 2, Endian.little);
  }
  return out;
}

/// Floats in [-1, 1] → little-endian PCM16 (same rounding as the web worklet: ×32768 below zero, ×32767 above).
Uint8List floatToPcm16(List<double> samples) {
  final out = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    var v = samples[i];
    if (v.isNaN) v = 0;
    v = v < -1 ? -1 : (v > 1 ? 1 : v);
    out.setInt16(i * 2, (v < 0 ? v * 32768 : v * 32767).truncate(), Endian.little);
  }
  return out.buffer.asUint8List();
}

/// Root-mean-square level of a PCM16 frame, 0..1.
double pcm16Rms(Uint8List bytes) {
  final n = bytes.length ~/ 2;
  if (n == 0) return 0;
  final view = ByteData.sublistView(bytes);
  var sum = 0.0;
  for (var i = 0; i < n; i++) {
    final v = view.getInt16(i * 2, Endian.little) / 32768.0;
    sum += v * v;
  }
  return math.sqrt(sum / n);
}

/// Tracks when queued agent audio will have finished playing (like the web page's `S.head`).
class PlaybackClock {
  /// Below this RMS a chunk is the model's silent padding: nothing the mic could pick up as echo.
  static const double audibleLevel = 0.004;

  DateTime? _until;
  // Audible runs still queued or playing, oldest first (padding between them is not audible). Pruned as they end.
  final List<(DateTime, DateTime)> _audible = [];
  // Every chunk with its loudness (start, end, RMS): the echo the gate expects right now ([levelAt]).
  final List<(DateTime, DateTime, double)> _levels = [];

  /// Adds [byteLength] bytes of 24 kHz PCM16 queued at [now]; [level] = the chunk's RMS (see [pcm16Rms]), 1 if unknown.
  void add(int byteLength, DateTime now, {double level = 1}) {
    final start = (_until == null || _until!.isBefore(now)) ? now : _until!;
    _until = start.add(Duration(microseconds: (pcm16Seconds(byteLength, kSpeakerSampleRate) * 1e6).round()));
    _levels.removeWhere((r) => r.$2.isBefore(now.subtract(const Duration(seconds: 2))));
    _levels.add((start, _until!, level));
    if (level < audibleLevel) return;
    _audible.removeWhere((r) => r.$2.isBefore(now.subtract(const Duration(seconds: 1))));
    if (_audible.isNotEmpty && !_audible.last.$2.isBefore(start)) {
      _audible.last = (_audible.last.$1, _until!); // continues the current run
    } else {
      _audible.add((start, _until!));
    }
  }

  /// Playback was cut (interrupted / hang up).
  void clear() {
    _until = null;
    _audible.clear();
    _levels.clear();
  }

  /// The loudest agent chunk playing in the last [window] up to [now] (0 when it is quiet): the echo the mic may be
  /// picking up right now comes from what played a moment ago (speaker + room latency).
  double levelAt(DateTime now, {Duration window = const Duration(milliseconds: 250)}) {
    final from = now.subtract(window);
    var top = 0.0;
    for (final r in _levels) {
      if (r.$1.isAfter(now) || r.$2.isBefore(from)) continue;
      if (r.$3 > top) top = r.$3;
    }
    return top;
  }

  /// True while audio is still playing at [now] (+ a short tail for the speaker's own latency).
  bool isPlaying(DateTime now, {Duration tail = const Duration(milliseconds: 200)}) => _until != null && now.isBefore(_until!.add(tail));

  /// True only while the agent's voice is really coming out of the speaker at [now] (+ [tail] for the room's echo):
  /// queued silent padding and the time before an audible chunk starts do not count.
  bool isAudible(DateTime now, {Duration tail = const Duration(milliseconds: 150)}) =>
      _audible.any((r) => !now.isBefore(r.$1) && now.isBefore(r.$2.add(tail)));

  /// How much queued audio is still to play at [now] (zero when nothing is queued).
  Duration remaining(DateTime now) => _until == null || !_until!.isAfter(now) ? Duration.zero : _until!.difference(now);
}

/// Live captions: consecutive chunks of the same speaker join one line; a new turn starts a new line.
class CaptionLine {
  final String role; // user | agent
  String text;

  /// When the line started (its first words), for the transcript's `t`.
  final DateTime at;

  CaptionLine(this.role, this.text, {DateTime? at}) : at = at ?? DateTime.now();
}

class CaptionLog {
  CaptionLog({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final DateTime Function() _now;
  final List<CaptionLine> lines = [];
  final List<Object> _ordered = []; // CaptionLine | tool entry map, in the order they happened
  bool _open = false;

  void add(String role, String chunk) {
    if (chunk.isEmpty) return;
    if (_open && lines.isNotEmpty && lines.last.role == role) {
      lines.last.text += chunk;
    } else {
      final line = CaptionLine(role, chunk.trimLeft(), at: _now());
      lines.add(line);
      _ordered.add(line);
      _open = true;
    }
  }

  /// The model finished its turn: the next chunk starts a new line even from the same speaker.
  void closeTurn() => _open = false;

  /// A tool call (kept in the transcript for the admin's session view; never shown as a caption).
  void addTool(String name, Map<String, dynamic> args, bool ok) {
    _ordered.add({'role': 'tool', 'name': name, 'args': args, 'ok': ok, '_at': _now()});
    _open = false;
  }

  /// [zero] = when the recording started (Team calls v2): every row then carries `t`, the seconds since that moment
  /// (1 decimal, never negative), so Admin can seek the recording to a line. Without it the rows are as before.
  List<Map<String, dynamic>> toTranscript({DateTime? zero}) => [
        for (final e in _ordered)
          if (e is CaptionLine)
            {'role': e.role, 'text': e.text.trim(), if (zero != null) 't': transcriptT(e.at, zero)}
          else
            {
              for (final kv in (e as Map).entries)
                if (kv.key != '_at') '${kv.key}': kv.value,
              if (zero != null && e['_at'] is DateTime) 't': transcriptT(e['_at'] as DateTime, zero),
            }
      ];
}

/// Seconds from [zero] to [at], one decimal, 0 at the least.
double transcriptT(DateTime at, DateTime zero) {
  final ms = at.difference(zero).inMilliseconds;
  return ms <= 0 ? 0 : (ms / 100).round() / 10;
}

// ---------------- call sounds (ringback + pick-up: call_quality.dart; ambience: assets/sounds/assistant_ambience.wav) ----

/// Mono PCM16 samples of a WAV file plus its sample rate; null for anything else.
({int sampleRate, Uint8List pcm})? wavPcm16(Uint8List wav) {
  if (wav.length < 44) return null;
  final b = ByteData.sublistView(wav);
  String tag(int at) => String.fromCharCodes(wav.sublist(at, at + 4));
  if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
  int? rate;
  var pos = 12;
  while (pos + 8 <= wav.length) {
    final id = tag(pos);
    final size = b.getUint32(pos + 4, Endian.little);
    final body = pos + 8;
    if (id == 'fmt ') {
      final format = b.getUint16(body, Endian.little);
      final channels = b.getUint16(body + 2, Endian.little);
      final bits = b.getUint16(body + 14, Endian.little);
      if (format != 1 || channels != 1 || bits != 16) return null;
      rate = b.getUint32(body + 4, Endian.little);
    } else if (id == 'data') {
      if (rate == null) return null;
      final end = (body + size).clamp(body, wav.length);
      return (sampleRate: rate, pcm: Uint8List.fromList(wav.sublist(body, end - (end - body) % 2)));
    }
    pos = body + size + (size.isOdd ? 1 : 0);
  }
  return null;
}

/// A bundled call sound (mono PCM16 WAV) as speaker PCM: 24 kHz, whatever rate the file was made at (a sound
/// generated at another rate must not play at the wrong speed). Null when it is not a mono PCM16 WAV.
Uint8List? speakerPcm(Uint8List wav) {
  final parsed = wavPcm16(wav);
  if (parsed == null || parsed.pcm.isEmpty) return null;
  return parsed.sampleRate == kSpeakerSampleRate ? parsed.pcm : resamplePcm16(parsed.pcm, parsed.sampleRate, kSpeakerSampleRate);
}

/// Linear-interpolation resampling of mono PCM16 to [to] Hz (used once per call for the 8 kHz ambience loop).
/// Loop-aware: the last samples interpolate towards the first one so the loop stays seamless.
Uint8List resamplePcm16(Uint8List pcm, int from, int to) {
  if (from == to) return pcm;
  final src = pcm16Samples(pcm);
  if (src.isEmpty) return Uint8List(0);
  final n = (src.length * to / from).round();
  final out = ByteData(n * 2);
  for (var i = 0; i < n; i++) {
    final x = i * from / to;
    final k = x.floor();
    final f = x - k;
    final a = src[k % src.length], c = src[(k + 1) % src.length];
    out.setInt16(i * 2, (a + (c - a) * f).round(), Endian.little);
  }
  return out.buffer.asUint8List();
}

/// Ringback schedule ([CallTuning]): [rings] rings, one every [period]; the agent "picks up" in the pause after the last
/// ring (owner, 2026-11-29: «رنة عادية وقصيرة» — 2 rings, ≈ 4.7 s from the tap). If the line is not ready yet it keeps
/// ringing until it is (or the setup times out).
class RingPlan {
  static const period = CallTuning.ringPeriod;
  static const tone = CallTuning.ringOn;
  static const firstRingAfter = CallTuning.ringFirstAfter;

  final int rings;
  const RingPlan([this.rings = CallTuning.rings]);

  /// When the minimum rings are over (end of the last ring's tone + a short beat), from the call tap.
  Duration get minimumDone => firstRingAfter + period * (rings - 1) + tone + const Duration(milliseconds: 300);
}

/// One ring followed by silence up to [RingPlan.period]: the buffer the native side loops while it rings (iOS on its own
/// player node, Android mixed into the call track), so a route change at the start of the call cannot swallow a ring.
Uint8List ringLoop(Uint8List tone) {
  final total = (kSpeakerSampleRate * RingPlan.period.inMilliseconds ~/ 1000) * 2;
  final out = Uint8List(math.max(total, tone.length - tone.length % 2));
  out.setRange(0, tone.length - tone.length % 2, tone);
  return out;
}

/// «Call ended»: three soft bell-like notes falling G5 → E5 → C5 (a gentle major arpeggio, like a modern phone), each
/// with a quick smooth attack and a natural decay, overlapping slightly, then a smooth fade to silence. A touch of 2nd
/// and 3rd harmonic so a phone speaker (weak below ~600 Hz) still renders it clearly. Peak ≈ −8 dBFS: calm, not harsh.
/// 24 kHz mono PCM16, ~0.85 s. Replaces the old «تو تو تو» beeps (owner, build 36: «صوت تسكير الخط مش حلو»).
Uint8List endTone() {
  const rate = kSpeakerSampleRate;
  const notes = [783.99, 659.25, 523.25]; // G5, E5, C5
  const step = 0.16, attack = 0.012, decay = 0.17, noteLen = 0.5, peak = 0.4;
  final total = ((step * (notes.length - 1) + noteLen) * rate).round();
  final mix = List<double>.filled(total, 0);
  for (var n = 0; n < notes.length; n++) {
    final f = notes[n], at = (n * step * rate).round(), len = (noteLen * rate).round();
    for (var k = 0; k < len && at + k < total; k++) {
      final t = k / rate;
      final a = t < attack ? 0.5 - 0.5 * math.cos(math.pi * t / attack) : math.exp(-(t - attack) / decay);
      final w = 2 * math.pi * f * t;
      mix[at + k] += a * (math.sin(w) + 0.22 * math.sin(2 * w) * math.exp(-t / 0.08) + 0.06 * math.sin(3 * w));
    }
  }
  final top = mix.fold<double>(0, (m, v) => math.max(m, v.abs()));
  final fade = (0.06 * rate).round();
  for (var i = 0; i < total; i++) {
    var v = mix[i] / (top == 0 ? 1 : top) * peak;
    if (i >= total - fade) v *= 0.5 + 0.5 * math.cos(math.pi * (i - (total - fade)) / fade);
    mix[i] = v;
  }
  return floatToPcm16(mix);
}

/// A mono PCM16 WAV file around [pcm] (for sharing a generated sound; the app plays raw PCM).
Uint8List pcm16Wav(Uint8List pcm, int sampleRate) {
  final b = ByteData(44);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      b.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + pcm.length, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, sampleRate, Endian.little);
  b.setUint32(28, sampleRate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  b.setUint32(40, pcm.length, Endian.little);
  return Uint8List.fromList([...b.buffer.asUint8List(), ...pcm]);
}

// ---------------- silence on the line ----------------

enum SilenceAction { none, nudge1, nudge2, hangUp }

/// «ألو، انت معايا؟» (owner, build 36): after the agent has finished speaking, if the customer says nothing for [first],
/// the phone sends `[SILENCE_1]` (the agent asks «ألو يا (اسمه)، انت معايا؟»); if after that answer it is silent again for
/// [second], `[SILENCE_2]` (a short goodbye + end_call); and if the line is still open [giveUp] after that, the phone hangs
/// up itself. Any customer speech starts over. Pure Dart, driven by the call's 250 ms tick.
class SilenceWatch {
  static const nudge1Text = '[SILENCE_1]';
  static const nudge2Text = '[SILENCE_2]';

  SilenceWatch({this.first = const Duration(seconds: 12), this.second = const Duration(seconds: 10), this.giveUp = const Duration(seconds: 12)});

  final Duration first, second, giveUp;

  int _stage = 0; // 0 = waiting, 1 = [SILENCE_1] sent, 2 = [SILENCE_2] sent, 3 = hung up
  DateTime? _quietSince;
  DateTime? _nudge2At;

  int get stage => _stage;

  /// The customer spoke (a transcription or real mic speech): everything starts over.
  void customerSpoke(DateTime now) {
    if (_stage >= 3) return;
    _stage = 0;
    _nudge2At = null;
    _quietSince = now;
  }

  /// Called on every tick. [agentBusy] = the agent's turn is open, its voice is playing or a tool is running (or it has
  /// not finished its first turn yet); [blocked] = handoff, ending, a goodbye already under way: nothing is sent then.
  SilenceAction check(DateTime now, {required bool agentBusy, required bool blocked}) {
    if (_stage == 2) {
      if (now.difference(_nudge2At!) >= giveUp) {
        _stage = 3;
        return SilenceAction.hangUp;
      }
      return SilenceAction.none;
    }
    if (_stage >= 3) return SilenceAction.none;
    if (agentBusy || blocked) {
      _quietSince = now;
      return SilenceAction.none;
    }
    final since = _quietSince ??= now;
    final quiet = now.difference(since);
    if (_stage == 0 && quiet >= first) {
      _stage = 1;
      _quietSince = now;
      return SilenceAction.nudge1;
    }
    if (_stage == 1 && quiet >= second) {
      _stage = 2;
      _nudge2At = now;
      return SilenceAction.nudge2;
    }
    return SilenceAction.none;
  }
}

/// «Transferring you…»: two soft rising notes (E5 → A5), smooth envelope, peak ≈ −10 dBFS, ~0.55 s. Played when the call
/// moves to a colleague (never the hang-up tone: the call goes on).
Uint8List transferTone() {
  const rate = kSpeakerSampleRate, notes = [659.25, 880.0], step = 0.2, len = 0.35, peak = 0.32;
  final total = ((step + len) * rate).round();
  final mix = List<double>.filled(total, 0);
  for (var n = 0; n < notes.length; n++) {
    final at = (n * step * rate).round();
    for (var k = 0; k < (len * rate).round() && at + k < total; k++) {
      final t = k / rate;
      final a = t < 0.015 ? 0.5 - 0.5 * math.cos(math.pi * t / 0.015) : math.exp(-(t - 0.015) / 0.12);
      mix[at + k] += a * (math.sin(2 * math.pi * notes[n] * t) + 0.18 * math.sin(4 * math.pi * notes[n] * t));
    }
  }
  final top = mix.fold<double>(0, (m, v) => math.max(m, v.abs()));
  final fade = (0.04 * rate).round();
  for (var i = 0; i < total; i++) {
    var v = mix[i] / (top == 0 ? 1 : top) * peak;
    if (i >= total - fade) v *= 0.5 + 0.5 * math.cos(math.pi * (i - (total - fade)) / fade);
    mix[i] = v;
  }
  return floatToPcm16(mix);
}
