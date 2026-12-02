import 'dart:async';

import 'package:flutter/foundation.dart';

enum VoicePhase {
  ready,
  starting,
  listening,
  reviewing,
  thinking,
  speaking,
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
}

abstract interface class VoiceDevice {
  Future<List<String>> initialize();
  Future<void> listen({
    required String locale,
    required void Function(String, bool) onResult,
    required void Function(double) onLevel,
    required void Function() onDone,
    required void Function() onError,
  });
  Future<void> stopListening();
  Future<void> cancelListening();
  Future<void> speak(String text, String language, void Function() onStarted);
  Future<void> stopSpeaking();
}

class VoiceDeviceFailure implements Exception {
  const VoiceDeviceFailure(this.problem);
  final VoiceProblem problem;
}

/// One foreground speech turn. Closing never cancels an already submitted chat
/// request: its result stays in chat, but late callbacks cannot play audio.
class VoiceSession extends ChangeNotifier {
  VoiceSession({
    required this.device,
    required this.send,
    required this.canSend,
  });
  final VoiceDevice device;
  final Future<String?> Function(String) send;
  final bool Function() canSend;
  VoicePhase phase = VoicePhase.ready;
  VoiceProblem? problem;
  String transcript = '';
  String reply = '';
  double level = 0;
  int _turn = 0;
  bool _submitted = false;
  bool _closed = false;
  Future<void>? _closing;
  bool _deliveryBlocked = false;
  String _language = 'ar';

  bool get canStart =>
      !_closed &&
      !_deliveryBlocked &&
      ![
        VoicePhase.starting,
        VoicePhase.listening,
        VoicePhase.thinking,
      ].contains(phase);
  bool _current(int turn) => !_closed && _turn == turn;
  void _change(VoicePhase value) {
    if (_closed) return;
    phase = value;
    notifyListeners();
  }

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
    transcript = '';
    reply = '';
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
          notifyListeners();
          if (finalResult && words.trim().isNotEmpty) unawaited(_submit(turn));
        },
        onLevel: (value) {
          if (!_current(turn) || phase != VoicePhase.listening) return;
          level = value.clamp(0, 1);
          notifyListeners();
        },
        onDone: () {
          if (_current(turn) && !_submitted) {
            level = 0;
            _change(
              transcript.trim().isEmpty
                  ? VoicePhase.ready
                  : VoicePhase.reviewing,
            );
          }
        },
        onError: () {
          if (!_current(turn) || _submitted) return;
          _turn++;
          problem = VoiceProblem.recognition;
          level = 0;
          _change(VoicePhase.failed);
          unawaited(device.cancelListening().catchError((_) {}));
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

  Future<void> finishListening() async {
    if (phase != VoicePhase.listening) return;
    final turn = _turn;
    _change(VoicePhase.reviewing);
    level = 0;
    try {
      await device.stopListening();
    } catch (_) {
      if (_current(turn) && !_submitted) {
        problem = VoiceProblem.recognition;
        _change(VoicePhase.failed);
      }
    }
  }

  Future<void> submitReviewed() => _submit(_turn);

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
      final language = RegExp(r'[\u0600-\u06ff]').hasMatch(answer)
          ? 'ar'
          : _language == 'ar'
          ? 'en'
          : _language;
      await device.speak(answer, language, () {
        if (_current(turn)) _change(VoicePhase.speaking);
      });
      if (_current(turn)) _change(VoicePhase.ready);
    } catch (_) {
      if (!_current(turn)) return;
      await device.stopSpeaking().catchError((_) {});
      if (!_current(turn)) return;
      problem = reply.isEmpty ? VoiceProblem.delivery : VoiceProblem.playback;
      _deliveryBlocked = reply.isEmpty;
      _change(VoicePhase.failed);
    }
  }

  Future<void> interrupt() async {
    if (_closed) return;
    ++_turn;
    level = 0;
    _change(VoicePhase.ready);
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
        ? ['ar-ly', 'ar-sa', 'ar']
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
