import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// The Gemini Live wire protocol (as proven in the owner's Otlop app).
/// Pure Dart, so it is unit-tested.

const String kMicMime = 'audio/pcm;rate=16000';

/// A function the model wants the app to run (e.g. `remember`).
class LiveToolCall {
  const LiveToolCall(this.id, this.name, this.args);
  final String id;
  final String name;
  final Map<String, dynamic> args;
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
  String? error;

  /// The handle that lets the call continue on a new connection.
  String? resumeHandle;
}

/// Frames arrive as text or as binary UTF-8 JSON. Null for anything else.
LiveServerEvent? parseLiveFrame(Object? frame) {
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
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final event = LiveServerEvent();
  if (decoded.containsKey('setupComplete')) event.setupComplete = true;
  final content = decoded['serverContent'];
  if (content is Map) {
    if (content['interrupted'] == true) event.interrupted = true;
    if (content['turnComplete'] == true) event.turnComplete = true;
    final input = content['inputTranscription'];
    if (input is Map && input['text'] is String && input['text'] != '') {
      event.inputText = input['text'] as String;
    }
    final output = content['outputTranscription'];
    if (output is Map && output['text'] is String && output['text'] != '') {
      event.outputText = output['text'] as String;
    }
    final turn = content['modelTurn'];
    if (turn is Map && turn['parts'] is List) {
      for (final part in turn['parts'] as List) {
        final data = part is Map && part['inlineData'] is Map
            ? (part['inlineData'] as Map)['data']
            : null;
        if (data is String && data.isNotEmpty) {
          try {
            event.audio.add(base64Decode(data));
          } catch (_) {}
        }
      }
    }
  }
  final toolCall = decoded['toolCall'];
  if (toolCall is Map && toolCall['functionCalls'] is List) {
    for (final call in toolCall['functionCalls'] as List) {
      if (call is! Map) continue;
      event.toolCalls.add(
        LiveToolCall(
          '${call['id'] ?? ''}',
          '${call['name'] ?? ''}',
          call['args'] is Map
              ? Map<String, dynamic>.from(call['args'] as Map)
              : <String, dynamic>{},
        ),
      );
    }
  }
  final resumption = decoded['sessionResumptionUpdate'];
  if (resumption is Map &&
      resumption['resumable'] != false &&
      resumption['newHandle'] is String &&
      resumption['newHandle'] != '') {
    event.resumeHandle = resumption['newHandle'] as String;
  }
  if (decoded.containsKey('goAway')) event.goAway = true;
  final error = decoded['error'];
  if (error is Map) {
    event.error = '${error['message'] ?? error['status'] ?? 'error'}';
  }
  return event;
}

/// First client message: exactly the setup the server locked into the token.
String liveSetupMessage(Map<String, dynamic> setup) {
  final copy = Map<String, dynamic>.from(setup);
  final model = '${copy['model'] ?? ''}';
  if (model.isNotEmpty && !model.startsWith('models/')) {
    copy['model'] = 'models/$model';
  }
  return jsonEncode({'setup': copy});
}

String liveAudioMessage(Uint8List pcm16k) => jsonEncode({
  'realtimeInput': {
    'audio': {'data': base64Encode(pcm16k), 'mimeType': kMicMime},
  },
});

/// One camera frame (JPEG) while the camera is on: the model sees it.
String liveVideoMessage(Uint8List jpeg) => jsonEncode({
  'realtimeInput': {
    'video': {'data': base64Encode(jpeg), 'mimeType': 'image/jpeg'},
  },
});

/// Sent when the customer mutes: Google stops waiting for the end of speech.
String liveAudioStreamEnd() => jsonEncode({
  'realtimeInput': {'audioStreamEnd': true},
});

/// The app's answer to the model's function calls. [silent]: the model
/// takes it in without starting to talk again (the face changes).
String liveToolResponse(
  LiveToolCall call,
  Map<String, dynamic> response, {
  bool silent = false,
}) => jsonEncode({
  'toolResponse': {
    'functionResponses': [
      {
        'id': call.id,
        'name': call.name,
        'response': silent ? {...response, 'scheduling': 'SILENT'} : response,
      },
    ],
  },
});

/// What the octopus is doing for the person during the call (an order being
/// prepared, a message written to the chat…), shown as a card on the screen.
class LiveTask {
  const LiveTask({
    required this.icon,
    required this.title,
    this.subtitle = '',
    this.state = '',
  });

  /// From a server tool's `show`, or null.
  static LiveTask? fromJson(Object? json) {
    if (json is! Map || json['title'] is! String) return null;
    return LiveTask(
      icon: '${json['icon'] ?? ''}',
      title: json['title'] as String,
      subtitle: '${json['subtitle'] ?? ''}',
      state: '${json['state'] ?? ''}',
    );
  }

  final String icon;
  final String title;
  final String subtitle;

  /// `waiting` (asks the person for a yes), `done`, or empty.
  final String state;
}

/// Tools the phone runs itself; the rest go to the server.
const liveFeelingTool = 'show_feeling';
const liveEndCallTool = 'end_call';

/// «عيون الأخطبوط»: nothing worth saying about the new picture, so the
/// phone drops whatever sound that turn would have made.
const liveQuietTool = 'stay_quiet';

/// A hidden text turn (the note that makes the octopus greet first).
String liveClientText(String text) => jsonEncode({
  'clientContent': {
    'turns': [
      {
        'role': 'user',
        'parts': [
          {'text': text},
        ],
      },
    ],
    'turnComplete': true,
  },
});

/// The WebSocket address with the single-use token.
Uri liveSocketUri(String wsUrl, String token) {
  final base = Uri.parse(wsUrl);
  return base.replace(
    queryParameters: {...base.queryParameters, 'access_token': token},
  );
}

/// One line of the call's captions and transcript.
class LiveLine {
  LiveLine(this.role, this.text);
  final String role; // 'user' or 'model'
  String text;
}

/// Transcriptions arrive in pieces: a piece joins the last line of the same
/// speaker, a new speaker starts a new line.
void addTranscript(List<LiveLine> lines, String role, String piece) {
  if (piece.isEmpty) return;
  if (lines.isNotEmpty && lines.last.role == role) {
    lines.last.text += piece;
  } else {
    lines.add(LiveLine(role, piece.trimLeft()));
  }
}

/// One mouth step of the octopus's voice, in milliseconds.
const liveLevelFrameMs = 20;

/// Loudness of 24 kHz PCM16 audio per [liveLevelFrameMs], as mouth openness
/// from 0 (silent) to 1 (loud). A soft curve keeps quiet syllables visible.
List<double> pcmLevels(Uint8List pcm, {int sampleRate = 24000}) {
  final perFrame = sampleRate * liveLevelFrameMs ~/ 1000;
  final samples = pcm.length ~/ 2;
  if (samples == 0) return const [];
  final data = ByteData.sublistView(pcm);
  final levels = <double>[];
  for (var start = 0; start < samples; start += perFrame) {
    final end = math.min(start + perFrame, samples);
    var sum = 0.0;
    for (var i = start; i < end; i++) {
      final value = data.getInt16(i * 2, Endian.little) / 32768;
      sum += value * value;
    }
    final rms = math.sqrt(sum / (end - start));
    final open = ((rms - .012) / .16).clamp(0.0, 1.0);
    levels.add(math.pow(open, .7).toDouble());
  }
  return levels;
}

/// Loudness (RMS, 0–1) of 16 kHz PCM16 mic audio.
double micLevel(Uint8List pcm) {
  final samples = pcm.length ~/ 2;
  if (samples == 0) return 0;
  final data = ByteData.sublistView(pcm);
  var sum = 0.0;
  for (var i = 0; i < samples; i++) {
    final value = data.getInt16(i * 2, Endian.little) / 32768;
    sum += value * value;
  }
  return math.sqrt(sum / samples);
}

/// The person is talking above this level (about -36 dBFS).
const liveSpeechLevel = .016;

/// While the octopus is heard, only this much louder (about -22 dBFS) counts
/// as the person cutting in; leftover echo stays under it.
const liveBargeInLevel = .08;

/// The room still rings a moment after the octopus's last word.
const liveEchoTail = Duration(milliseconds: 350);
