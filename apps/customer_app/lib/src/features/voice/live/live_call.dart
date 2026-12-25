import 'dart:async';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../links/current_location.dart';
import 'call_audio.dart';
import 'live_protocol.dart';
import 'translate_language.dart';

enum LiveCallState { connecting, talking, ended, failed }

typedef LiveSocketConnector = WebSocketChannel Function(Uri uri);

/// One Gemini Live call. The server gives a single-use token with the prompt,
/// voice and voice detection locked in; the phone then talks to Google
/// directly: mic audio up, the octopus's voice down, and the customer can
/// interrupt any time (Google's voice detection + the phone's echo canceller).
class LiveCall extends ChangeNotifier {
  LiveCall({
    required this.api,
    this.voice,
    this.translate,
    this.drive = false,
    CallAudioPort? audio,
    LiveSocketConnector? connect,
  }) : _audio = audio ?? NativeCallAudio(),
       _connect = connect ?? WebSocketChannel.connect;

  /// The hidden note that makes the octopus greet first.
  static const opening =
      '(المكالمة بدأت توا. سلّم على الشخص بتحية ليبية قصيرة ودافية.)';

  final ChatFlexApiClient api;

  /// The Gemini voice the person picked (null = the server's default).
  final String? voice;

  /// Interpreter mode: the other person's language, or null for a chat.
  final TranslateLanguage? translate;

  /// «في السيارة»: hands-free while driving (short answers, big buttons).
  final bool drive;

  /// The octopus's face: how it feels about what it is saying.
  OctopusFeeling feeling = OctopusFeeling.neutral;

  /// What it is doing for the person right now (an order, a note…).
  LiveTask? task;

  /// The hidden note that starts an interpreter session. It spells the job
  /// out too, so even a server without interpreter mode translates.
  static String interpreterOpening(TranslateLanguage language) =>
      '(بدأت جلسة الترجمة توا. انت ترجمان فوري بين الليبي و${language.arabic} (${language.english}): '
      'أي كلام عربي تسمعه قوله بال${language.english}، وأي كلام بال${language.english} قوله بالليبي، '
      'بنفس المعنى وبصيغة المتكلم، بلا أي زيادة ولا رد من عندك. '
      'عرّف بروحك باختصار للطرفين، جملة بالليبي وجملة بال${language.english}، وبعدها استنى.)';
  final CallAudioPort _audio;
  final LiveSocketConnector _connect;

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

  /// Lets the call go on over a new connection (Google ends one every ~10
  /// minutes, or the network blinks).
  String? _resumeHandle;
  int _socketGeneration = 0;
  bool _resuming = false;
  int _resumed = 0;
  Timer? _feelingReset;
  Timer? _endTimer;

  Future<void> start() async {
    try {
      final call = await api.startLiveCall(
        voice: voice,
        translate: translate?.code,
        mode: drive && translate == null ? 'drive' : null,
      );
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
      await _open(call);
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

  /// Opens a connection to Google with a token and its locked setup.
  Future<void> _open(Map<String, dynamic> call) async {
    final generation = ++_socketGeneration;
    final socket = _connect(
      liveSocketUri(call['ws_url'] as String, call['token'] as String),
    );
    await socket.ready;
    await _frames?.cancel();
    _frames = socket.stream.listen(
      (frame) {
        if (generation == _socketGeneration) _onFrame(frame);
      },
      onDone: () {
        if (generation == _socketGeneration) unawaited(_lost());
      },
      onError: (_) {
        if (generation == _socketGeneration) unawaited(_lost());
      },
    );
    // The setup must be the first message: only then does the mic go here.
    socket.sink.add(
      liveSetupMessage(Map<String, dynamic>.from(call['setup'] as Map)),
    );
    _socket = socket;
  }

  /// The connection closed: carry on over a new one when the call is still
  /// going and Google gave a handle, otherwise end it.
  Future<void> _lost() async {
    if (_closing) return;
    if (!_ready || !await _resume()) await _finish(failed: !_ready);
  }

  /// Reconnects with the resumption handle: same octopus, same conversation.
  Future<bool> _resume() async {
    final id = _sessionId;
    final handle = _resumeHandle;
    if (id == null || handle == null || _resuming || _closing) return false;
    _resuming = true;
    try {
      final old = _socket;
      final call = await api.resumeLiveCall(id, handle);
      if (_closing) return false;
      _resumed++;
      await _open(call);
      try {
        await old?.sink.close();
      } catch (_) {}
      return true;
    } catch (_) {
      return false;
    } finally {
      _resuming = false;
    }
  }

  void _onFrame(Object? frame) {
    final event = parseLiveFrame(frame);
    if (event == null || _closing) return;
    if (event.error != null) {
      unawaited(_lost());
      return;
    }
    if (event.resumeHandle != null) _resumeHandle = event.resumeHandle;
    if (event.setupComplete && !_ready) {
      _ready = true;
      state = LiveCallState.talking;
      final language = translate;
      _socket?.sink.add(
        liveClientText(
          language == null ? opening : interpreterOpening(language),
        ),
      );
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        seconds++;
        if (seconds >= _maxSeconds) unawaited(hangUp());
        notifyListeners();
      });
    }
    if (event.interrupted) {
      _hushed = false;
      _cutOff++;
      unawaited(_audio.flush());
      _resetMouth();
      _setSpeaking(false);
    }
    for (final chunk in _hushed ? const <Uint8List>[] : event.audio) {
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
    if (event.outputText != null && !_hushed) {
      addTranscript(lines, 'model', event.outputText!);
    }
    for (final call in event.toolCalls) {
      unawaited(_runTool(call));
    }
    if (event.turnComplete) {
      _hushed = false;
      _setSpeaking(false, after: true);
      // The face goes back to calm a little after it stops talking.
      _feelingReset?.cancel();
      if (feeling != OctopusFeeling.neutral) {
        _feelingReset = Timer(const Duration(seconds: 4), () {
          feeling = OctopusFeeling.neutral;
          notifyListeners();
        });
      }
    }
    // Google closes a connection after ~10 minutes: the call moves to a new
    // one with the resumption handle, or ends politely without one.
    if (event.goAway) {
      unawaited(
        _resume().then((moved) {
          if (!moved) unawaited(hangUp());
        }),
      );
    }
    notifyListeners();
  }

  /// The octopus acts while it talks. Its face and «سكّر» run here; the
  /// rest (owner's «remember this», memory, chat notes, prices, orders) run
  /// on the server, which checks the person's own last words before an
  /// order is placed or cancelled.
  Future<void> _runTool(LiveToolCall call) async {
    if (call.name == liveFeelingTool) {
      _feelingReset?.cancel();
      feeling = OctopusFeeling.byName('${call.args['feeling'] ?? ''}');
      notifyListeners();
      if (!_closing) {
        _socket?.sink.add(liveToolResponse(call, {'ok': true}, silent: true));
      }
      return;
    }
    if (call.name == liveQuietTool) {
      // Some models still say «باهي» before going quiet: cut that too.
      _hush();
      if (!_closing) {
        _socket?.sink.add(liveToolResponse(call, {'ok': true}, silent: true));
      }
      return;
    }
    if (call.name == liveEndCallTool) {
      if (!_closing) _socket?.sink.add(liveToolResponse(call, {'ok': true}));
      _endAfterGoodbye();
      return;
    }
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
    } else if (id != null) {
      try {
        response = await api.liveTool(
          id,
          call.name,
          call.args,
          heard: lastHeard,
          canLocate: canLocate,
        );
        final shown = LiveTask.fromJson(response.remove('show'));
        if (shown != null) {
          task = shown;
          notifyListeners();
        }
      } catch (_) {
        response = {'error': 'it did not work, tell them briefly'};
      }
    } else {
      response = {'error': 'unknown tool'};
    }
    if (!_closing) _socket?.sink.add(liveToolResponse(call, response));
  }

  /// What the person said last (the yes before an order goes through).
  String get lastHeard {
    for (final line in lines.reversed) {
      if (line.role == 'user' && line.text.trim().isNotEmpty) {
        return line.text.trim();
      }
    }
    return '';
  }

  /// Hangs up once the goodbye has been heard, at most 8 seconds later.
  void _endAfterGoodbye() {
    _endTimer?.cancel();
    var waited = 0;
    _endTimer = Timer.periodic(const Duration(milliseconds: 300), (timer) {
      waited += 300;
      final quiet = !_playEnd
          .add(const Duration(milliseconds: 500))
          .isAfter(DateTime.now());
      if ((quiet && waited >= 900) || waited >= 8000) {
        timer.cancel();
        unawaited(hangUp());
      }
    });
  }

  /// The person shared where they are (the call asked for it): the character
  /// prepares the ride with it.
  void locationArrived() {
    task = null;
    if (_ready && !_closing) _socket?.sink.add(liveClientText(locationNote));
    notifyListeners();
  }

  static const locationNote =
      '(موقع الشخص الحالي وصل توا. استعمل prepare_order من جديد بنفس الطلب و"current":true، واقراله السعر واسأله «نأكد الطلب؟».)';

  /// Clears the task card (the person tapped it away).
  void dismissTask() {
    task = null;
    notifyListeners();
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
        _socket?.sink.add(liveAudioMessage(_gate(event)));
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
  Uint8List _gate(Uint8List pcm) {
    final level = micLevel(pcm);
    final now = DateTime.now();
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

  DateTime _lastFrame = DateTime.fromMillisecondsSinceEpoch(0);

  /// Sends what the camera sees so the octopus can explain what is in front
  /// of the person: a frame when the scene changed, or while they are
  /// talking (every couple of seconds), never a stream of the same picture.
  void sendFrame(Uint8List jpeg, {bool changed = true}) {
    if (!_ready || _closing || state != LiveCallState.talking) return;
    final now = DateTime.now();
    final talking = now.difference(_heard) < const Duration(seconds: 2);
    final due = now.difference(_lastFrame) >= const Duration(seconds: 2);
    if (changed || _forceFrame || (talking && due)) {
      _forceFrame = false;
      _lastFrame = now;
      _framesSent++;
      _socket?.sink.add(liveVideoMessage(jpeg));
      // Only now does the octopus have something to look at: asking it
      // earlier made it answer «I can't see anything».
      final note = _pendingNote;
      if (note != null) {
        _pendingNote = null;
        _noteTimer?.cancel();
        _socket?.sink.add(liveClientText(note));
      } else if (changed && guiding) {
        _watchGuide(now);
      } else if (changed && eyes) {
        _watchEyes(now);
      }
    }
  }

  /// The next frame goes out even if the scene looks the same.
  bool _forceFrame = false;
  Timer? _noteTimer;

  /// A quick button («شنو قدامي؟», «اقرالي»…): the note goes with the next
  /// picture, so the octopus answers about what is in front of the person
  /// right now. Without a picture within a few seconds it goes anyway.
  void ask(String note) {
    if (!_ready || _closing || state != LiveCallState.talking) return;
    _pendingNote = note;
    _forceFrame = true;
    _noteTimer?.cancel();
    _noteTimer = Timer(const Duration(seconds: 3), () {
      final pending = _pendingNote;
      if (pending == null || _closing) return;
      _pendingNote = null;
      _socket?.sink.add(liveClientText(pending));
    });
  }

  /// «علّمني خطوة بخطوة»: the octopus guides one step at a time while it
  /// watches, and speaks up by itself when it sees the step done or a mistake.
  bool guiding = false;
  DateTime _lastNudge = DateTime.fromMillisecondsSinceEpoch(0);

  void setGuiding(bool on) {
    if (guiding == on) return;
    guiding = on;
    _lastNudge = DateTime.now();
    if (on) {
      ask(guideStartNote);
    } else if (_ready && !_closing) {
      _socket?.sink.add(liveClientText(guideStopNote));
    }
    notifyListeners();
  }

  /// Gemini only talks when spoken to: while guiding, a clearly new picture
  /// with the person quiet and the octopus silent gets it to look again,
  /// at most every 12 seconds so it never chatters.
  void _watchGuide(DateTime now) {
    if (speaking) return;
    if (now.difference(_heard) < const Duration(seconds: 3)) return;
    if (now.difference(_lastNudge) < const Duration(seconds: 12)) return;
    _lastNudge = now;
    _socket?.sink.add(liveClientText(guideWatchNote));
  }

  /// «عيون الأخطبوط»: like Meta's Muse glasses, the octopus keeps watching
  /// and speaks up by itself when it sees something worth saying (a thing
  /// the person was looking for, a danger, a price), and stays quiet
  /// otherwise. It also keeps in mind where it saw things («وين مفاتيحي؟»).
  bool eyes = false;
  DateTime _lastLook = DateTime.fromMillisecondsSinceEpoch(0);

  /// The current turn's sound is being dropped (the octopus chose silence).
  bool _hushed = false;
  int _hushes = 0;

  void setEyes(bool on) {
    if (eyes == on) return;
    eyes = on;
    _lastLook = DateTime.now();
    if (on) {
      ask(eyesStartNote.called);
    } else if (_ready && !_closing) {
      _socket?.sink.add(liveClientText(eyesStopNote.called));
    }
    notifyListeners();
  }

  /// A clearly new picture while nobody is talking: the octopus looks again
  /// and decides itself whether to say anything, at most every 8 seconds.
  void _watchEyes(DateTime now) {
    if (speaking) return;
    if (now.difference(_heard) < const Duration(seconds: 3)) return;
    if (now.difference(_lastLook) < eyesEvery) return;
    _lastLook = now;
    _socket?.sink.add(liveClientText(eyesWatchNote.called));
  }

  /// The shortest gap between two looks (shorter only in tests).
  @visibleForTesting
  Duration eyesEvery = const Duration(seconds: 8);

  void _hush() {
    _hushed = true;
    _hushes++;
    unawaited(_audio.flush());
    _resetMouth();
    _setSpeaking(false);
    notifyListeners();
  }

  static const eyesStartNote =
      '(الشخص شغّل «عيون الأخطبوط»: انت تشوف معاه بالكاميرا طول الوقت كيف صاحب واقف جنبه. قوله في جملة قصيرة إنك تشوف معاه وشن تشوف توا. '
      'بعدها لما توصلك «صورة جديدة»، احكي بس لو فيه حاجة جديدة تستاهل، وإلا استعمل stay_quiet بلا ولا كلمة. وخلي في بالك وين تشوف الحاجات باش لو سألك «وين حطيت…؟» تقوله.)';

  static const eyesWatchNote =
      '(صورة جديدة من «عيون الأخطبوط». لو فيها حاجة جديدة ومفيدة للشخص (حاجة يدوّر عليها، خطر، سعر، تاريخ، كتابة مهمة، حاجة سأل عليها قبل)، قولها في جملة وحدة قصيرة. '
      'لو لا، أو قلتها قبل، استعمل stay_quiet وما تقولش حتى كلمة.)';

  static const eyesStopNote =
      '(الشخص وقّف «عيون الأخطبوط». ما تعلّقش على الصور من روحك، بس جاوب لما يسألك.)';

  /// What to tell the octopus with the first picture of the camera or screen.
  String? _pendingNote;

  /// Tells the octopus the camera just opened, so it says what it sees.
  void cameraOpened() => _pendingNote = cameraNote;

  /// Tells the octopus the person started sharing their screen.
  void screenOpened() => _pendingNote = screenNote;

  static const screenNote =
      '(الشخص شارك شاشة موبايله معاك توا، والصورة اللي وصلتك هي شاشته وتتبدل كل ما يتحرك، حتى وهو في تطبيقات ثانية. قوله باختصار شن تشوف في الشاشة، ووجّهه خطوة بخطوة: قوله وين يضغط بالضبط.)';

  static const lookNote =
      '(الشخص ضغط «شنو قدامي؟». قوله باختصار شن تشوف في الصورة توا، ولو فيه حاجة مهمة (تحذير، تاريخ صلاحية، سعر، خطر) نبّهه عليها.)';

  static const readNote =
      '(الشخص ضغط «اقرالي». اقراله الكتابة اللي في الصورة توا بالحرف وبالترتيب، والأرقام والأسعار والتواريخ بالضبط. لو هي فاتورة قوله المجموع وأهم البنود، ولو دوا قوله اسمه وجرعته وتاريخ صلاحيته. لو الكتابة مش واضحة قوله يقرّب ولا يثبّت ولا يشعل الضو.)';

  static const translateNote =
      '(الشخص ضغط «ترجملي». ترجمله بالليبي أي كتابة أجنبية تشوفها في الصورة توا (لافتة، علبة، منيو، ورقة)، جملة جملة. ولو الكتابة عربية اشرحله معناها باختصار.)';

  static const guideStartNote =
      '(الشخص شغّل «علّمني خطوة بخطوة» وانت تشوفه بالكاميرا. لو مش واضح شن يبي يدير اسأله. بعدين أعطيه خطوة وحدة بس في كل مرة، قصيرة وواضحة، واستنى لين يقول «تم» ولا تشوف في الصورة إنه دارها، وبعدها الخطوة اللي بعدها. لو شفت غلطة ولا خطر نبّهه فوراً.)';

  static const guideWatchNote =
      '(صورة جديدة من الكاميرا وانت توجّه فيه خطوة بخطوة. لو كمّل الخطوة قوله «ممتاز» والخطوة الجاية، ولو فيه غلطة ولا خطر نبّهه. ولو مازال يخدم فيها قوله كلمة تشجيع قصيرة بس.)';

  static const guideStopNote =
      '(الشخص وقّف «خطوة بخطوة». كمل معاه محادثة عادية.)';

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
    _clock?.cancel();
    _quiet?.cancel();
    _feelingReset?.cancel();
    _endTimer?.cancel();
    _noteTimer?.cancel();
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
    'guided': guiding,
    'eyes': eyes,
    'hushed': _hushes,
    'routes': _routes,
    'last_error': _lastAudioError,
    'speaker': speakerOn,
    'muted': muted,
    'translate': translate?.code,
    'drive': drive,
    'resumed': _resumed,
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
