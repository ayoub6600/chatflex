import 'dart:convert';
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

/// Sent when the customer mutes: Google stops waiting for the end of speech.
String liveAudioStreamEnd() => jsonEncode({
  'realtimeInput': {'audioStreamEnd': true},
});

/// The app's answer to the model's function calls.
String liveToolResponse(LiveToolCall call, Map<String, dynamic> response) =>
    jsonEncode({
      'toolResponse': {
        'functionResponses': [
          {'id': call.id, 'name': call.name, 'response': response},
        ],
      },
    });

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
