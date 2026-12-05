import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:io' show Platform;
import 'dart:convert';

import 'package:customer/app/support_assistant/assistant_models.dart';
import 'package:customer/app/support_assistant/recording_queue.dart';
import 'package:customer/utils/api_utils.dart';
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:http_parser/http_parser.dart';

class AssistantResult<T> {
  final T? data;
  final int status;

  /// Server reason (e.g. not_allowed, daily_limit, busy) or `network`.
  final String? reason;

  /// A ready sentence from the server, shown as is when present.
  final String? message;

  const AssistantResult({this.data, this.status = 0, this.reason, this.message});

  bool get ok => data != null;
}

/// The only door from the app to the assistant: the Otlop API (Sanctum token). No Google key is ever in the app; a call
/// gets a single-use token from the server.
/// 'ios' | 'android' for the session start (null on other platforms / tests that override it).
String? Function() assistantPlatformOf = () => kIsWeb ? null : (Platform.isIOS ? 'ios' : (Platform.isAndroid ? 'android' : null));
String? get assistantPlatform => assistantPlatformOf();

class AssistantApi {
  static const _timeout = Duration(seconds: 20);
  static const _toolTimeout = Duration(seconds: 8);

  static Uri _uri(String path) => Uri.parse('${ApiUtils.baseUrl}/assistant/$path');

  /// An id as ONE path segment (a `/`, `..` or `?` in it can never reach another endpoint).
  static String _id(String id) => id == '.' || id == '..' ? '_' : Uri.encodeComponent(id);

  static Future<Map<String, String>> _headers() => ApiUtils.authHeaders();

  static Future<({Map<String, dynamic>? body, int status})> _send(Future<http.Response> Function() call, Duration timeout) async {
    try {
      final r = await call().timeout(timeout);
      dynamic body;
      try {
        body = r.body.isEmpty ? null : jsonDecode(r.body);
      } catch (_) {
        body = null;
      }
      return (body: body is Map ? Map<String, dynamic>.from(body) : null, status: r.statusCode);
    } catch (_) {
      return (body: null, status: 0);
    }
  }

  static AssistantResult<T> _failure<T>(Map<String, dynamic>? body, int status) => AssistantResult<T>(
        status: status,
        reason: '${body?['reason'] ?? body?['error'] ?? (status == 0 ? 'network' : 'unknown')}',
        message: body?['message'] is String && (body!['message'] as String).trim().isNotEmpty ? body['message'] as String : null,
      );

  /// GET /assistant/config. [AssistantConfig.off] when the server says no (enabled false, 401/403, 404 while the
  /// feature is not deployed) or there is no login; null for a transient failure (offline, timeout, throttled, 5xx),
  /// so the caller keeps what it had instead of hiding the button over a network blip.
  static Future<AssistantConfig?> config() async {
    if (ApiUtils.getToken().isEmpty) return AssistantConfig.off;
    final r = await _send(() async => http.get(_uri('config'), headers: await _headers()), const Duration(seconds: 10));
    return configFromResponse(r.status, r.body);
  }

  static AssistantConfig? configFromResponse(int status, Map<String, dynamic>? body) {
    if (status == 200 && body != null) return AssistantConfig.fromJson(body);
    if (status == 401 || status == 403 || status == 404) return AssistantConfig.off;
    return null;
  }

  static Future<AssistantResult<AssistantSessionStart>> start({
    required String agentId,
    required String mode,
    double? latitude,
    double? longitude,
    bool resume = false,
    String? transferFrom,
  }) async {
    final r = await _send(
      () async => http.post(_uri('sessions'),
          headers: await _headers(),
          body: jsonEncode({
            'agent_id': agentId,
            'mode': mode,
            // text chat: the server hands back the last chat with this agent when it is under an hour old
            if (resume) 'resume': true,
            // the team explains phone steps for this phone (e.g. pasting a USSD code in the iPhone's Phone app);
            // blind mode itself is read by the server from the account
            if (assistantPlatform != null) 'platform': assistantPlatform,
            // a colleague took over: the server carries the conversation (and its context) over from that session
            if (transferFrom != null) 'transfer_from': transferFrom,
            if (latitude != null && longitude != null) 'latitude': latitude,
            if (latitude != null && longitude != null) 'longitude': longitude,
          })),
      _timeout,
    );
    if (r.status >= 200 && r.status < 300 && r.body != null) {
      final s = AssistantSessionStart.fromJson(r.body!);
      if (s.sessionId.isNotEmpty && (mode != 'call' || (s.call != null && s.call!.token.isNotEmpty))) {
        return AssistantResult(data: s, status: r.status);
      }
    }
    return _failure(r.body, r.status);
  }

  /// GET /assistant/history?agent_id=&limit= — the earlier conversations with [agentId], oldest first. Null when the
  /// history could not be loaded (the chat still opens, just without them).
  static Future<List<AssistantHistorySession>?> history(String agentId, {int limit = 80}) async {
    final uri = _uri('history').replace(queryParameters: {'agent_id': agentId, 'limit': '$limit'});
    final r = await _send(() async => http.get(uri, headers: await _headers()), const Duration(seconds: 12));
    if (r.status != 200 || r.body == null) return null;
    return AssistantHistorySession.listFrom(r.body);
  }

  /// POST /assistant/sessions/{id}/tool — the JSON is forwarded unchanged to the model as the function response, so even
  /// an error status keeps the server's body (it says what went wrong in model terms).
  static Future<Map<String, dynamic>> tool(String sessionId, String name, Map<String, dynamic> args) async {
    final r = await _send(
      () async => http.post(_uri('sessions/${_id(sessionId)}/tool'), headers: await _headers(), body: jsonEncode({'name': name, 'args': args})),
      _toolTimeout,
    );
    if (r.body != null) return r.body!;
    return {'ok': false, 'error': r.status == 0 ? 'network' : 'tool_unavailable'};
  }

  static Future<AssistantResult<AssistantReply>> message(String sessionId, {String? text, String? audioBase64, String? audioMime}) async {
    final r = await _send(
      () async => http.post(_uri('sessions/${_id(sessionId)}/message'),
          headers: await _headers(),
          body: jsonEncode({
            if (text != null) 'text': text,
            if (audioBase64 != null) 'audio_base64': audioBase64,
            if (audioBase64 != null) 'audio_mime': audioMime ?? 'audio/wav',
          })),
      const Duration(seconds: 45),
    );
    if (r.status >= 200 && r.status < 300 && r.body != null) {
      return AssistantResult(data: AssistantReply.fromJson(r.body!), status: r.status);
    }
    return _failure(r.body, r.status);
  }

  /// POST /assistant/sessions/{id}/end — best effort.
  static Future<void> end(String sessionId, {required int seconds, List<Map<String, dynamic>> usage = const [], List<Map<String, dynamic>> transcript = const []}) async {
    await _send(
      () async => http.post(_uri('sessions/${_id(sessionId)}/end'),
          headers: await _headers(), body: jsonEncode({'seconds': seconds, 'usage': usage, 'transcript': transcript})),
      const Duration(seconds: 15),
    );
  }

  // ---------- «فريق أطلب يتصل»: a call the team places (stay feedback) ----------

  static Future<List<IncomingTeamCall>> incomingCalls() async {
    if (ApiUtils.getToken().isEmpty) return const [];
    final r = await _send(() async => http.get(_uri('calls/incoming'), headers: await _headers()), const Duration(seconds: 10));
    final list = r.body?['calls'];
    return list is List
        ? list.whereType<Map>().map((m) => IncomingTeamCall.fromJson(Map<String, dynamic>.from(m))).where((c) => IncomingTeamCall.isSafeCallId(c.callId)).toList()
        : const [];
  }

  /// POST /assistant/calls/{id}/answer — the same shape as a session start (call token + setup + greeting).
  static Future<AssistantResult<AssistantSessionStart>> answerCall(String callId) async {
    final r = await _send(() async => http.post(_uri('calls/${_id(callId)}/answer'), headers: await _headers()), _timeout);
    if (r.status == 200 && r.body != null) {
      final s = AssistantSessionStart.fromJson({...r.body!, 'session_id': r.body!['call_id'], 'mode': 'call'});
      if (s.sessionId.isNotEmpty && s.call != null && s.call!.token.isNotEmpty) return AssistantResult(data: s, status: r.status);
    }
    return _failure(r.body, r.status);
  }

  static Future<void> declineCall(String callId, {bool timeout = false}) async {
    await _send(() async => http.post(_uri('calls/${_id(callId)}/decline'), headers: await _headers(), body: jsonEncode({'timeout': timeout})), _toolTimeout);
  }

  static Future<Map<String, dynamic>> callTool(String callId, String name, Map<String, dynamic> args) async {
    final r = await _send(
      () async => http.post(_uri('calls/${_id(callId)}/tool'), headers: await _headers(), body: jsonEncode({'name': name, 'args': args})),
      _toolTimeout,
    );
    if (r.body != null) return r.body!;
    return {'ok': false, 'error': r.status == 0 ? 'network' : 'tool_unavailable'};
  }

  static Future<void> endCall(String callId, {required int seconds, List<Map<String, dynamic>> usage = const [], List<Map<String, dynamic>> transcript = const []}) async {
    await _send(
      () async => http.post(_uri('calls/${_id(callId)}/end'),
          headers: await _headers(), body: jsonEncode({'seconds': seconds, 'usage': usage, 'transcript': transcript})),
      const Duration(seconds: 15),
    );
  }

  /// v3 (SPEC As built A1): POST assistant/calls/{id}/heartbeat every 10 s while answered (and while ringing).
  /// Returns false when the server says the call is over (`ok:false, error:'call_over'`) → hang up / close the ring;
  /// null when it could not tell (offline, an older API without the route: 404/405) → keep going.
  static Future<bool?> heartbeat(String callId) async {
    final r = await _send(() async => http.post(_uri('calls/${_id(callId)}/heartbeat'), headers: await _headers()), _toolTimeout);
    return heartbeatGoesOn(r.status, r.body);
  }

  static bool? heartbeatGoesOn(int status, Map<String, dynamic>? body) {
    if (status == 200 && body?['ok'] == false && body?['error'] == 'call_over') return false;
    if (status == 410) return false;
    if (status == 200 && body?['ok'] == true) return true;
    return null;
  }

  /// GET /assistant/calls/{id}: is this ring still ringing? null = unknown (offline / old API).
  static Future<bool?> stillRinging(String callId) async {
    final r = await _send(() async => http.get(_uri('calls/${_id(callId)}'), headers: await _headers()), _toolTimeout);
    if (r.status == 404 || r.status == 410) return false;
    final status = r.body?['status']?.toString();
    if (r.status != 200 || status == null) return null;
    return status == 'ringing';
  }

  /// v3 (SPEC As built A2): the iOS PushKit token, so the team's ring comes through CallKit. True when saved.
  static Future<bool> saveVoipToken({required String token, required String environment, required String bundleId}) async {
    final r = await _send(
      () async => http.post(_uri('devices/voip'),
          headers: await _headers(),
          body: jsonEncode({'token': token, 'platform': 'ios', 'app': 'customer', 'bundle_id': bundleId, 'environment': environment})),
      _toolTimeout,
    );
    return r.status == 200 && r.body?['success'] == true;
  }

  /// POST /assistant/calls/{id}/live — the owner sees a team call's last caption rows live (optional, Team calls v2).
  /// False when the server wants no more: the call is over, or an older API without the route.
  static Future<bool> liveCaptions(String callId, List<Map<String, dynamic>> lines) async {
    final r = await _send(
      () async => http.post(_uri('calls/${_id(callId)}/live'), headers: await _headers(), body: jsonEncode({'lines': lines})),
      _toolTimeout,
    );
    return liveCaptionsGoOn(r.status, r.body);
  }

  static bool liveCaptionsGoOn(int status, Map<String, dynamic>? body) {
    if (body?['ok'] == false && body?['error'] == 'call_over') return false;
    if (status == 404 || status == 405 || status == 410) return false; // no such route / call on this server
    return true;
  }

  /// The recording of a finished call (multipart `audio`, audio/mp4) → the queue's verdict for this try:
  /// a team call / callback → POST /assistant/calls/{id}/recording; a call the customer started (each agent of a
  /// transfer is its own session) → POST /assistant/sessions/{id}/recording.
  static Future<UploadOutcome> uploadRecording(PendingRecording p) async {
    if (ApiUtils.getToken().isEmpty) return UploadOutcome.retry;
    try {
      final base = p.kind == RecordingKind.session ? 'sessions' : 'calls';
      final req = http.MultipartRequest('POST', _uri('$base/${_id(p.callId)}/recording'));
      final headers = await _headers();
      headers.removeWhere((k, _) => k.toLowerCase() == 'content-type'); // the multipart boundary sets its own
      req.headers.addAll(headers);
      req.files.add(await http.MultipartFile.fromPath('audio', p.path, filename: '${_id(p.callId)}.m4a', contentType: MediaType('audio', 'mp4')));
      // optional (Team calls v2): the recorder's start = the zero of the transcript's `t`, and the file's length
      if (p.startedAt != null) req.fields['started_at'] = p.startedAt!.toUtc().toIso8601String();
      if (p.seconds != null) req.fields['seconds'] = '${p.seconds}';
      final res = await req.send().timeout(const Duration(seconds: 90));
      final body = await res.stream.bytesToString().timeout(const Duration(seconds: 20), onTimeout: () => '');
      return uploadOutcomeFor(res.statusCode, reason: uploadReasonOf(body));
    } catch (_) {
      return UploadOutcome.retry;
    }
  }

  static Future<AssistantHandoff?> handoff(String sessionId) async {
    final r = await _send(() async => http.get(_uri('sessions/${_id(sessionId)}/handoff'), headers: await _headers()), _timeout);
    if (r.status != 200) return null;
    return AssistantHandoff.tryParse(r.body);
  }
}
