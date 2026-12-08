import 'dart:async';

import 'package:api_client/api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'call_audio.dart';
import 'live_protocol.dart';

enum LiveCallState { connecting, talking, ended, failed }

enum LiveVisualSource { camera, screen }

typedef LiveSocketConnector = WebSocketChannel Function(Uri uri);

/// One Gemini Live call. The server gives a single-use token with the prompt,
/// voice and voice detection locked in; the phone then talks to Google
/// directly: mic audio up, the octopus's voice down, and the customer can
/// interrupt any time (Google's voice detection + the phone's echo canceller).
class LiveCall extends ChangeNotifier {
  LiveCall({
    required this.api,
    this.voice,
    CallAudioPort? audio,
    LiveSocketConnector? connect,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _audio = audio ?? NativeCallAudio(),
       _connect = connect ?? WebSocketChannel.connect;

  /// The hidden note that makes the octopus greet first. Use the phone's
  /// local time without sending its location or timezone identifier.
  static String openingAt(DateTime local) {
    final greeting = switch (local.hour) {
      >= 5 && < 12 => 'صباح الخير',
      >= 17 && < 23 => 'مسا الخير',
      _ => 'هلا بيك',
    };
    return '(المكالمة بدأت توا. ابدأ بتحية ليبية قصيرة ودافية: «$greeting». لا تفترض شن كان يدير قبل المكالمة.)';
  }

  final ChatFlexApiClient api;

  /// The Gemini voice the person picked (null = the server's default).
  final String? voice;
  final CallAudioPort _audio;
  final LiveSocketConnector _connect;
  final DateTime Function() _now;

  LiveCallState state = LiveCallState.connecting;

  /// Why it failed: a server code such as `voice_limit`, or null.
  String? errorCode;
  bool speakerOn = true;
  bool muted = false;

  /// True while the octopus's voice is coming in.
  bool speaking = false;
  final List<LiveLine> lines = [];
  int seconds = 0;

  /// Mouth openness per 20 ms of the octopus's voice, on the playback clock,
  /// so the lips move with what is heard (not with when it arrived).
  final List<double> _levels = [];
  DateTime? _levelsStart;
  DateTime _playEnd = DateTime.fromMillisecondsSinceEpoch(0);

  int? _sessionId;
  int _maxSeconds = 600;
  WebSocketChannel? _socket;
  StreamSubscription<Object?>? _frames;
  StreamSubscription<Object?>? _mic;
  Timer? _clock;
  Timer? _quiet;
  bool _ready = false;
  bool _closing = false;

  Future<void> start() async {
    try {
      final call = await api.startLiveCall(voice: voice);
      _sessionId = call['session_id'] as int?;
      _callStart = DateTime.now();
      _maxSeconds = (call['max_seconds'] as int?) ?? _maxSeconds;
      await _audio.start(speaker: speakerOn);
      // The first call after opening the app was silent until a restart of
      // the app: starting the audio a second time, once iOS has settled the
      // session, then forcing the loudspeaker does the same thing at once.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await _audio.stop();
      await _audio.start(speaker: speakerOn);
      _mic = _audio.events.listen(_onAudioEvent);
      final socket = _connect(
        liveSocketUri(call['ws_url'] as String, call['token'] as String),
      );
      _socket = socket;
      await socket.ready;
      _frames = socket.stream.listen(
        _onFrame,
        onDone: () => unawaited(_finish(failed: !_ready)),
        onError: (_) => unawaited(_finish(failed: true)),
      );
      socket.sink.add(
        liveSetupMessage(Map<String, dynamic>.from(call['setup'] as Map)),
      );
    } on DioException catch (error) {
      final data = error.response?.data;
      errorCode = data is Map && data['code'] is String
          ? data['code'] as String
          : null;
      await _finish(failed: true);
    } catch (_) {
      await _finish(failed: true);
    }
  }

  void _onFrame(Object? frame) {
    final event = parseLiveFrame(frame);
    if (event == null || _closing) return;
    if (event.error != null) {
      unawaited(_finish(failed: true));
      return;
    }
    if (event.setupComplete && !_ready) {
      _ready = true;
      state = LiveCallState.talking;
      _socket?.sink.add(liveClientText(openingAt(_now().toLocal())));
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        seconds++;
        if (seconds >= _maxSeconds) unawaited(hangUp());
        notifyListeners();
      });
    }
    if (event.interrupted) {
      _cutOff++;
      unawaited(_audio.flush());
      _resetMouth();
      _setSpeaking(false);
    }
    for (final chunk in event.audio) {
      // Calls showed Gemini's voice reaching the phone in 2-3 s, scheduled
      // with no error, yet unheard until the first interruption reset the
      // player. Reset it the same way before the first words.
      if (_audioChunks == 0) unawaited(_audio.flush());
      _audioChunks++;
      _audioBytes += chunk.length;
      _firstAudioMs ??= _callStart == null
          ? null
          : DateTime.now().difference(_callStart!).inMilliseconds;
      unawaited(_audio.play(chunk).catchError((Object _) => _playErrors++));
      _queueMouth(chunk);
      _setSpeaking(true);
    }
    if (event.inputText != null) addTranscript(lines, 'user', event.inputText!);
    if (event.outputText != null) {
      addTranscript(lines, 'model', event.outputText!);
    }
    for (final call in event.toolCalls) {
      unawaited(_runTool(call));
    }
    if (event.turnComplete) _setSpeaking(false, after: true);
    // Google closes a connection after ~10 minutes; the call ends politely.
    if (event.goAway) unawaited(hangUp());
    notifyListeners();
  }

  /// The owner said «remember this»: saved on the server for every chat
  /// and call, then the model is told so it can confirm out loud.
  Future<void> _runTool(LiveToolCall call) async {
    Map<String, dynamic> response;
    final id = _sessionId;
    final text = call.args['text'];
    if (call.name == 'remember' && id != null && text is String) {
      try {
        await api.rememberInLiveCall(id, text);
        response = {'saved': true};
      } catch (_) {
        response = {
          'saved': false,
          'error': 'not saved, ask them to try again',
        };
      }
    } else {
      response = {'error': 'unknown tool'};
    }
    if (!_closing) _socket?.sink.add(liveToolResponse(call, response));
  }

  /// How open the mouth is right now (0 closed, 1 wide), read every frame.
  double mouth() {
    final start = _levelsStart;
    if (start == null) return 0;
    final index =
        DateTime.now().difference(start).inMilliseconds ~/ liveLevelFrameMs;
    return index >= 0 && index < _levels.length ? _levels[index] : 0;
  }

  void _queueMouth(Uint8List pcm) {
    final now = DateTime.now();
    if (_levelsStart == null || !_playEnd.isAfter(now)) {
      _levels.clear();
      _levelsStart = now;
      _playEnd = now;
    }
    final levels = pcmLevels(pcm);
    _levels.addAll(levels);
    _playEnd = _playEnd.add(
      Duration(milliseconds: levels.length * liveLevelFrameMs),
    );
  }

  void _resetMouth() {
    _levels.clear();
    _levelsStart = null;
    _playEnd = DateTime.fromMillisecondsSinceEpoch(0);
  }

  void _setSpeaking(bool value, {bool after = false}) {
    _quiet?.cancel();
    if (value || !after) {
      speaking = value;
      return;
    }
    // The last audio is still playing for a moment after the turn ends.
    final left = _playEnd.difference(DateTime.now());
    _quiet = Timer(
      left.isNegative
          ? Duration.zero
          : left + const Duration(milliseconds: 150),
      () {
        speaking = false;
        notifyListeners();
      },
    );
  }

  /// When the person last spoke clearly (for sending a camera frame then).
  DateTime _heard = DateTime.fromMillisecondsSinceEpoch(0);
  int _loudRun = 0;

  void _onAudioEvent(Object? event) {
    if (event is Uint8List) {
      if (_ready && !muted && !_closing) {
        final now = _now();
        final heard = _heard;
        final pcm = _gate(event, now);
        // A short question may finish before another camera callback. Send
        // the freshest already-captured view ahead of the first speech packet,
        // even if a simple luminance diff did not notice the scene change.
        if (_heard == now && now.difference(heard) >= _speechGap) {
          _sendLatestVisual(now, force: true);
        }
        _socket?.sink.add(liveAudioMessage(pcm));
      }
      return;
    }
    if (event is! Map) return;
    switch (event['type']) {
      case 'route':
        final loud = event['speaker'] == true;
        // The phone fell back to the earpiece by itself (seen on build 9):
        // put the octopus back on the loudspeaker the person chose, once a
        // second at most so a headset change can't loop.
        if (!loud && _wantSpeaker && _ready && !_closing) {
          final now = DateTime.now();
          if (now.difference(_speakerFixed) > const Duration(seconds: 1)) {
            _speakerFixed = now;
            unawaited(_audio.setSpeaker(true).catchError((Object _) {}));
          }
        }
        speakerOn = loud;
        _routes =
            '${_routes.length > 40 ? _routes.substring(_routes.length - 40) : _routes}${speakerOn ? 'S' : 'E'}';
        notifyListeners();
      case 'error':
        _playErrors++;
        _lastAudioError = '${event['message'] ?? ''}';
      case 'interrupted':
        _audioInterruptions++;
      case 'resumed':
        _audioResumes++;
    }
  }

  /// Echo guard, like the big voice assistants: the phone's echo canceller
  /// leaves a little of the octopus's own voice on a loud speaker, and Google
  /// would take it for the person talking. While the octopus is heard, only
  /// clearly louder sound (the person cutting in) goes through; the rest is
  /// sent as silence so the stream keeps its timing.
  Uint8List _gate(Uint8List pcm, DateTime now) {
    final level = micLevel(pcm);
    final echoing = _playEnd.add(liveEchoTail).isAfter(now);
    if (!echoing) {
      _loudRun = 0;
      if (level >= liveSpeechLevel) _heard = now;
      return pcm;
    }
    _loudRun = level >= liveBargeInLevel ? _loudRun + 1 : 0;
    if (_loudRun >= 2) {
      _heard = now;
      return pcm;
    }
    return Uint8List(pcm.length);
  }

  static const _speechGap = Duration(milliseconds: 600);
  static const _frameInterval = Duration(seconds: 1);
  static const _frameMaxAge = Duration(milliseconds: 1400);
  static const _idleRefresh = Duration(seconds: 3);
  LiveVisualSource? _visualSource;
  ({Uint8List jpeg, DateTime at, bool changed})? _latestVisual;
  DateTime? _lastSentCapture;
  DateTime? _lastVisualSend;
  Timer? _visualTimer;

  /// Cache the most recent valid frame in memory only, including frames too
  /// similar to the previous scene to send while idle. Never queue old frames.
  void sendFrame(
    Uint8List jpeg, {
    required LiveVisualSource source,
    required DateTime capturedAt,
    bool changed = true,
  }) {
    if (!_ready || _closing || _visualSource != source) return;
    final now = _now();
    final age = now.difference(capturedAt);
    final previous = _latestVisual;
    if (age.isNegative ||
        age > _frameMaxAge ||
        (previous != null && !capturedAt.isAfter(previous.at))) {
      return;
    }
    _latestVisual = (
      jpeg: jpeg,
      at: capturedAt,
      changed: changed || (previous?.changed ?? false),
    );
    _sendLatestVisual(now);
  }

  void _sendLatestVisual(DateTime now, {bool force = false}) {
    final frame = _latestVisual;
    if (!_ready || _closing || frame == null || frame.at == _lastSentCapture) {
      return;
    }
    final age = now.difference(frame.at);
    if (age.isNegative || age > _frameMaxAge) return;
    final lastSend = _lastVisualSend;
    final elapsed = lastSend == null
        ? _frameInterval
        : now.difference(lastSend);
    final talking = now.difference(_heard) < _frameMaxAge;
    if (!force &&
        !frame.changed &&
        !talking &&
        elapsed < _idleRefresh &&
        _pendingNote == null &&
        _lastSentCapture != null) {
      return;
    }
    // Gemini Live accepts up to one JPEG a second. If something changes
    // sooner, send the newest still-fresh capture when the budget opens.
    if (elapsed < _frameInterval) {
      _visualTimer ??= Timer(_frameInterval - elapsed, () {
        _visualTimer = null;
        _sendLatestVisual(_now(), force: true);
      });
      return;
    }
    _visualTimer?.cancel();
    _visualTimer = null;
    _lastVisualSend = now;
    _lastSentCapture = frame.at;
    _latestVisual = (jpeg: frame.jpeg, at: frame.at, changed: false);
    _framesSent++;
    _socket?.sink.add(liveVideoMessage(frame.jpeg));
    final note = _pendingNote;
    if (note != null) {
      _pendingNote = null;
      _socket?.sink.add(liveClientText(note));
    }
  }

  /// Forget old media immediately when sharing ends or the lens changes.
  void _clearVisual() {
    _visualTimer?.cancel();
    _visualTimer = null;
    _latestVisual = null;
    _lastSentCapture = null;
  }

  String? _pendingNote;

  void cameraOpened() => _openVisual(LiveVisualSource.camera, cameraNote);

  void screenOpened() => _openVisual(LiveVisualSource.screen, screenNote);

  void _openVisual(LiveVisualSource source, String note) {
    _clearVisual();
    _visualSource = source;
    _pendingNote = note;
  }

  void cameraLensChanged() {
    if (_visualSource == LiveVisualSource.camera) _clearVisual();
  }

  void visualClosed(LiveVisualSource source) {
    if (_visualSource != source) return;
    _clearVisual();
    _visualSource = null;
    _pendingNote = null;
  }

  static const screenNote =
      '(الشخص شارك شاشة موبايله معاك توا، والصورة اللي وصلتك هي شاشته وتتبدل كل ما يتحرك، حتى وهو في تطبيقات ثانية. قوله باختصار شن تشوف في الشاشة، ووجّهه خطوة بخطوة: قوله وين يضغط بالضبط.)';

  static const cameraNote =
      '(الشخص فتح الكاميرا توا. قوله باختصار شن تشوف قدامك، واسأله شن يبي يعرف عليه.)';

  /// The loudspeaker unless the person picked the earpiece.
  bool _wantSpeaker = true;
  DateTime _speakerFixed = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> toggleSpeaker() async {
    speakerOn = !speakerOn;
    _wantSpeaker = speakerOn;
    notifyListeners();
    try {
      await _audio.setSpeaker(speakerOn);
    } catch (_) {}
  }

  void toggleMute() {
    muted = !muted;
    if (muted && _ready) _socket?.sink.add(liveAudioStreamEnd());
    notifyListeners();
  }

  Future<void> hangUp() => _finish(failed: false);

  Future<void> _finish({required bool failed}) async {
    if (_closing) return;
    _closing = true;
    _clearVisual();
    _visualSource = null;
    _pendingNote = null;
    _clock?.cancel();
    _quiet?.cancel();
    speaking = false;
    _resetMouth();
    state = failed && !_ready ? LiveCallState.failed : LiveCallState.ended;
    notifyListeners();
    await _mic?.cancel();
    await _frames?.cancel();
    try {
      await _socket?.sink.close();
    } catch (_) {}
    await _audio.stop();
    final id = _sessionId;
    if (id != null) {
      try {
        await api.endLiveCall(
          id,
          seconds: seconds,
          usage: diagnostics(),
          transcript: [
            for (final line in lines.skip(
              lines.length > 400 ? lines.length - 400 : 0,
            ))
              if (line.text.trim().isNotEmpty)
                {'role': line.role, 'text': _clip(line.text.trim())},
          ],
        );
      } catch (_) {}
    }
  }

  // What the phone heard and played, saved with the call so a silent
  // octopus can be traced afterwards.
  DateTime? _callStart;
  int _audioChunks = 0;
  int _audioBytes = 0;
  int? _firstAudioMs;
  int _playErrors = 0;
  int _audioInterruptions = 0;
  int _audioResumes = 0;
  // Times Google stopped the octopus because it heard someone talk.
  int _cutOff = 0;
  int _framesSent = 0;
  String _routes = '';
  String? _lastAudioError;

  Map<String, Object?> diagnostics() => {
    'audio_chunks': _audioChunks,
    // 24 kHz mono PCM16: 48 bytes a millisecond.
    'audio_ms': _audioBytes ~/ 48,
    'first_audio_ms': _firstAudioMs,
    'play_errors': _playErrors,
    'interruptions': _audioInterruptions,
    'resumes': _audioResumes,
    'cut_off': _cutOff,
    'frames_sent': _framesSent,
    'routes': _routes,
    'last_error': _lastAudioError,
    'speaker': speakerOn,
    'muted': muted,
  };

  static String _clip(String text) =>
      text.length > 2000 ? text.substring(0, 2000) : text;

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_finish(failed: false));
    super.dispose();
  }
}
