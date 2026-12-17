import 'dart:async';

import 'package:flutter/foundation.dart';

enum VoicePhase {
  ready,
  greeting,
  starting,
  listening,
  thinking,
  speaking,
  paused,
  failed,
  closed,
}

enum VoiceProblem {
  unavailable,
  permission,
  language,
  recognition,
  delivery,
  playback,

  /// A free account used today's voice time; subscribing continues it.
  limit,
}

/// Thrown by [VoiceSession.send] when the server refuses a voice message
/// because the free voice time is used up.
class VoiceLimitReached implements Exception {
  const VoiceLimitReached();
}

abstract interface class VoiceDevice {
  /// Asks for microphone and speech permission the first time it runs.
  Future<List<String>> initialize();

  /// Listens for one stretch of speech. Voice chat leaves [listenFor] unset:
  /// a short pause ends the turn. Dictation sets it: the phone keeps
  /// listening through pauses, up to that long.
  Future<void> listen({
    required String locale,
    required void Function(String, bool) onResult,
    required void Function(double) onLevel,
    required void Function() onDone,
    required void Function() onError,
    Duration? listenFor,
  });
  Future<void> stopListening();
  Future<void> cancelListening();
  Future<void> speak(String text, String language, void Function() onStarted);
  Future<void> speakGreeting(
    String text,
    String language,
    void Function() onStarted,
  );
  Future<void> stopSpeaking();

  /// How open the speaker's mouth is right now, from 0 to 1. Read every frame
  /// by the character, so it must be cheap.
  double get mouth;
}

/// A voice that can start talking at the reply's first sentence while the
/// rest is still being written, then carry on with the rest.
abstract interface class EarlySpeech {
  /// Starts reading [sentence] out loud. False when it can't (then the reply
  /// plays whole, as usual).
  bool startEarly(String sentence, void Function() onStarted);

  /// After the opening sentence: plays the rest of [answer].
  Future<void> speakAfterEarly(
    String answer,
    String language,
    void Function() onStarted,
  );
}

/// The reply's first full sentence once the model has moved past it, or null
/// while it is still being written. Short openings ("باهي.") wait for more.
String? firstSpokenSentence(String text, {int maxLength = 240}) {
  final end = RegExp(r'[.!?؟…\n](?=\s)').firstMatch(text);
  if (end == null) return null;
  final sentence = text.substring(0, end.end).trim();
  if (sentence.length < 12 || sentence.length > maxLength) return null;
  return sentence;
}

class VoiceDeviceFailure implements Exception {
  const VoiceDeviceFailure(this.problem);
  final VoiceProblem problem;
}

/// A hands-free voice conversation: the assistant greets first, then listens,
/// answers out loud and listens again until it is paused or closed.
///
/// Closing never cancels an already submitted chat request: its result stays
/// in chat, but late callbacks cannot play audio.
class VoiceSession extends ChangeNotifier {
  VoiceSession({
    required this.device,
    required this.send,
    required this.canSend,
    this.greeting,
  });
  final VoiceDevice device;
  final Future<String?> Function(String) send;
  final bool Function() canSend;
  final String? greeting;
  VoicePhase phase = VoicePhase.ready;
  VoiceProblem? problem;
  String transcript = '';
  String reply = '';
  double level = 0;

  /// While muted the microphone stays off; the reply still plays.
  bool muted = false;
  int _turn = 0;
  int _silentTurns = 0;
  bool _submitted = false;
  bool _closed = false;
  bool _began = false;
  Future<void>? _closing;
  bool _deliveryBlocked = false;
  String _language = 'ar';
  bool _early = false;

  static const _maxSilentTurns = 2;

  bool get canStart =>
      !_closed &&
      !_deliveryBlocked &&
      ![
        VoicePhase.starting,
        VoicePhase.listening,
        VoicePhase.thinking,
      ].contains(phase);
  bool get closed => _closed;
  bool _current(int turn) => !_closed && _turn == turn;

  /// The reply's opening sentence arrived while the rest is still being
  /// written: start saying it now instead of waiting for the whole answer.
  void earlySentence(String sentence) {
    final voice = device;
    if (_closed || _early || phase != VoicePhase.thinking) return;
    if (voice is! EarlySpeech) return;
    final turn = _turn;
    _early = (voice as EarlySpeech).startEarly(sentence, () {
      if (_current(turn)) _change(VoicePhase.speaking);
    });
  }

  void _change(VoicePhase value) {
    if (_closed) return;
    phase = value;
    notifyListeners();
  }

  /// Opens the conversation. The microphone permission is asked for first,
  /// right after the person tapped the voice button (never at install, and
  /// never on top of the greeting); then it greets out loud and listens.
  Future<void> begin(String language) async {
    if (_began || _closed) return;
    _began = true;
    _language = language;
    final askTurn = ++_turn;
    _change(VoicePhase.starting);
    try {
      await device.initialize();
    } catch (_) {
      // Refused or unavailable: start() below reports it after the greeting.
    }
    if (!_current(askTurn)) return;
    final text = greeting?.trim() ?? '';
    if (text.isNotEmpty) {
      final turn = ++_turn;
      reply = text;
      _change(VoicePhase.greeting);
      try {
        await device.speakGreeting(text, language, () {});
      } catch (_) {
        // A missing voice must not block the conversation: listen anyway.
      }
      if (!_current(turn)) return;
    }
    if (phase == VoicePhase.starting || phase == VoicePhase.greeting) {
      _change(VoicePhase.ready);
    }
    await start(language);
  }

  /// Starts one listening turn.
  Future<void> start(String language) async {
    if (!canStart) return;
    if (!canSend()) {
      problem = VoiceProblem.delivery;
      _change(VoicePhase.failed);
      return;
    }
    final turn = ++_turn;
    _submitted = false;
    _language = language;
    muted = false;
    transcript = '';
    problem = null;
    level = 0;
    _change(VoicePhase.starting);
    try {
      await device.stopSpeaking();
      await device.cancelListening();
      if (!_current(turn)) return;
      final locales = await device.initialize();
      if (!_current(turn)) return;
      final locale = localeFor(locales, language);
      if (locale == null) throw const VoiceDeviceFailure(VoiceProblem.language);
      await device.listen(
        locale: locale,
        onResult: (words, finalResult) {
          if (!_current(turn) || _submitted) return;
          transcript = words;
          if (words.trim().isNotEmpty) _silentTurns = 0;
          notifyListeners();
          if (finalResult && words.trim().isNotEmpty) unawaited(_submit(turn));
        },
        onLevel: (value) {
          if (!_current(turn) || phase != VoicePhase.listening) return;
          level = value.clamp(0, 1);
          notifyListeners();
        },
        onDone: () {
          if (!_current(turn) || _submitted) return;
          level = 0;
          if (transcript.trim().isNotEmpty) {
            // Hands-free: what was heard so far is the question.
            unawaited(_submit(turn));
          } else {
            unawaited(_listenAgainAfterSilence(turn));
          }
        },
        onError: () {
          if (!_current(turn) || _submitted) return;
          level = 0;
          if (transcript.trim().isNotEmpty) {
            unawaited(_submit(turn));
            return;
          }
          // "No speech" is reported as an error by some engines.
          unawaited(_listenAgainAfterSilence(turn));
        },
      );
      if (_current(turn) && !_submitted && phase == VoicePhase.starting) {
        _change(VoicePhase.listening);
      }
    } catch (error) {
      if (!_current(turn) || _submitted) return;
      _turn++;
      problem = error is VoiceDeviceFailure
          ? error.problem
          : VoiceProblem.unavailable;
      _change(VoicePhase.failed);
      await device.cancelListening().catchError((_) {});
    }
  }

  Future<void> _listenAgainAfterSilence(int turn) async {
    await device.cancelListening().catchError((_) {});
    if (!_current(turn)) return;
    _silentTurns++;
    if (_silentTurns > _maxSilentTurns) {
      _silentTurns = 0;
      _change(VoicePhase.paused);
      return;
    }
    _change(VoicePhase.ready);
    await start(_language);
  }

  /// Stops listening now and sends what was heard.
  Future<void> finishListening() async {
    if (phase != VoicePhase.listening) return;
    final turn = _turn;
    level = 0;
    if (transcript.trim().isNotEmpty) {
      await _submit(turn);
      return;
    }
    try {
      await device.stopListening();
    } catch (_) {
      if (_current(turn) && !_submitted) {
        problem = VoiceProblem.recognition;
        _change(VoicePhase.failed);
      }
    }
  }

  Future<void> _submit(int turn) async {
    if (!_current(turn) || _submitted || transcript.trim().isEmpty) return;
    if (transcript.trim().length > 2000 || !canSend()) {
      _submitted = true;
      _deliveryBlocked = true;
      problem = VoiceProblem.delivery;
      _change(VoicePhase.failed);
      await device.cancelListening().catchError((_) {});
      return;
    }
    _submitted = true;
    _early = false;
    level = 0;
    _change(VoicePhase.thinking);
    try {
      await device.cancelListening();
      if (!_current(turn)) return;
      final answer = await send(transcript.trim());
      if (!_current(turn)) return;
      if (answer == null) {
        _deliveryBlocked = true;
        problem = VoiceProblem.delivery;
        _change(VoicePhase.failed);
        return;
      }
      reply = answer;
      void started() {
        if (_current(turn)) _change(VoicePhase.speaking);
      }

      final voice = device;
      if (_early && voice is EarlySpeech) {
        _early = false;
        await (voice as EarlySpeech).speakAfterEarly(
          answer,
          _replyLanguage(answer),
          started,
        );
      } else {
        await device.speak(answer, _replyLanguage(answer), started);
      }
      if (_current(turn)) await _afterReply();
    } catch (error) {
      if (!_current(turn)) return;
      if (error is VoiceLimitReached) {
        _deliveryBlocked = true;
        problem = VoiceProblem.limit;
        _change(VoicePhase.failed);
        return;
      }
      await device.stopSpeaking().catchError((_) {});
      if (!_current(turn)) return;
      problem = reply.isEmpty ? VoiceProblem.delivery : VoiceProblem.playback;
      _deliveryBlocked = reply.isEmpty;
      _change(VoicePhase.failed);
    }
  }

  String _replyLanguage(String answer) => RegExp(r'[؀-ۿ]').hasMatch(answer)
      ? 'ar'
      : _language == 'ar'
      ? 'en'
      : _language;

  Future<void> _afterReply() async {
    if (muted) {
      _change(VoicePhase.paused);
      return;
    }
    _change(VoicePhase.ready);
    await start(_language);
  }

  Future<void> retryPlayback() async {
    if (_closed ||
        phase != VoicePhase.failed ||
        problem != VoiceProblem.playback ||
        reply.isEmpty) {
      return;
    }
    final turn = ++_turn;
    problem = null;
    _change(VoicePhase.thinking);
    try {
      await device.speak(reply, _replyLanguage(reply), () {
        if (_current(turn)) _change(VoicePhase.speaking);
      });
      if (_current(turn)) await _afterReply();
    } catch (_) {
      if (!_current(turn)) return;
      await device.stopSpeaking().catchError((_) {});
      if (!_current(turn)) return;
      problem = VoiceProblem.playback;
      _change(VoicePhase.failed);
    }
  }

  /// One tap on the character does the obvious thing for the moment:
  /// cut a reply short and listen, send what was heard, or wake up.
  Future<void> tap() async {
    switch (phase) {
      case VoicePhase.greeting:
      case VoicePhase.speaking:
        await interrupt();
        await start(_language);
      case VoicePhase.listening:
        await finishListening();
      case VoicePhase.ready:
      case VoicePhase.paused:
        await start(_language);
      case VoicePhase.failed:
        if (problem == VoiceProblem.playback) {
          await retryPlayback();
        } else if (problem != VoiceProblem.permission &&
            problem != VoiceProblem.delivery &&
            problem != VoiceProblem.limit) {
          await start(_language);
        }
      case VoicePhase.starting:
      case VoicePhase.thinking:
      case VoicePhase.closed:
        return;
    }
  }

  /// Turns the microphone off or back on without leaving the conversation.
  Future<void> toggleMute() async {
    if (_closed) return;
    if (muted || phase == VoicePhase.paused) {
      muted = false;
      notifyListeners();
      if (phase == VoicePhase.paused || phase == VoicePhase.ready) {
        await start(_language);
      }
      return;
    }
    muted = true;
    if ([VoicePhase.starting, VoicePhase.listening].contains(phase)) {
      ++_turn;
      level = 0;
      await device.cancelListening().catchError((_) {});
      _change(VoicePhase.paused);
    } else {
      notifyListeners();
    }
  }

  Future<void> interrupt() async {
    if (_closed) return;
    ++_turn;
    level = 0;
    _change(VoicePhase.paused);
    await Future.wait([device.cancelListening(), device.stopSpeaking()])
        .catchError((_) => <void>[]);
  }

  Future<void> close() {
    if (_closing != null) return _closing!;
    _closed = true;
    ++_turn;
    phase = VoicePhase.closed;
    return _closing = Future.wait([
      device.cancelListening(),
      device.stopSpeaking(),
    ]).then<void>((_) {}).catchError((_) {});
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }

  static String? localeFor(Iterable<String> locales, String language) {
    final desired = language == 'ar'
        ? ['ar-ly', 'ar-tn', 'ar-sa', 'ar-ae', 'ar']
        : ['en-us', 'en'];
    for (final preference in desired) {
      for (final locale in locales) {
        final normalized = locale.toLowerCase().replaceAll('_', '-');
        if (normalized == preference || normalized.startsWith('$preference-')) {
          return locale;
        }
      }
    }
    return null;
  }
}
