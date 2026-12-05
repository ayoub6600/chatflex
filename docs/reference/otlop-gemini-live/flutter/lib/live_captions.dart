import 'dart:async';

import 'package:customer/app/support_assistant/live_protocol.dart';

/// Team calls v2: the owner watches a team call he ordered live in Admin. While a team call is answered, the phone sends
/// the last ≤ [maxLines] caption rows (replace, not append) at most every [every] — POST assistant/calls/{id}/live
/// `{lines:[{role:'u'|'b', text, t}]}`. Optional on the server: `{ok:false, error:'call_over'}` or a server without the
/// route stops the feed; any other failure is simply tried again with the next change. Pure Dart (the send is injected).
class LiveCaptionFeed {
  LiveCaptionFeed({required this.send, DateTime Function()? clock, Duration? every}) : _now = clock ?? DateTime.now, every = every ?? defaultEvery;

  /// Sends the rows; returns false when the server wants no more (call over / no such route).
  final Future<bool> Function(List<Map<String, dynamic>> lines) send;
  final DateTime Function() _now;

  static const defaultEvery = Duration(seconds: 3);

  /// v3 «تسمع المكالمة معانا؟»: the owner listens live → the answer says `every_ms` (1.5 s); never faster than 1 s.
  final Duration every;

  static Duration everyFor({required bool post, int? everyMs}) =>
      post && everyMs != null ? Duration(milliseconds: everyMs.clamp(1000, 3000)) : (post ? const Duration(milliseconds: 1500) : defaultEvery);
  static const maxLines = 40;

  String? _sent;
  DateTime? _sentAt;
  bool _inFlight = false;
  bool _stopped = false;

  bool get stopped => _stopped;

  /// The rows as the server wants them: user → `u`, agent → `b`, `t` = seconds since [zero] (when known).
  static List<Map<String, dynamic>> rows(List<CaptionLine> lines, {DateTime? zero}) {
    final from = lines.length > maxLines ? lines.length - maxLines : 0;
    return [
      for (final l in lines.sublist(from))
        if (l.text.trim().isNotEmpty)
          {'role': l.role == 'user' ? 'u' : 'b', 'text': l.text.trim(), if (zero != null) 't': transcriptT(l.at, zero)},
    ];
  }

  /// Called often (the call's tick): sends only when something changed and [every] has passed since the last send.
  void tick(List<CaptionLine> lines, {DateTime? zero}) {
    if (_stopped || _inFlight || lines.isEmpty) return;
    final now = _now();
    if (_sentAt != null && now.difference(_sentAt!) < every) return;
    final r = rows(lines, zero: zero);
    if (r.isEmpty) return;
    final sig = '${lines.length}:${r.last['text']}';
    if (sig == _sent) return;
    _inFlight = true;
    _sentAt = now;
    unawaited(() async {
      try {
        final more = await send(r);
        _sent = sig;
        if (!more) _stopped = true;
      } catch (_) {
        // the next tick tries again
      } finally {
        _inFlight = false;
      }
    }());
  }

  void stop() => _stopped = true;
}
