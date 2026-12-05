import 'dart:typed_data';

import 'package:customer/app/support_assistant/call_quality.dart';
import 'package:customer/app/support_assistant/live_protocol.dart';

/// Lifts a quiet voice before it goes to the agent (owner, build 36: «اللاقط لا يشتغل بشكل كويس، فما يسمعنيش كويس»;
/// ported from FaceCar 04d7121): a gentle automatic gain — up to 4× (12 dB) when the phone is held away from the mouth,
/// down at once when the voice is loud — with a soft knee so it never clips. Silence and echo-gated frames stay as they
/// are, and the gain never adapts to room noise (below [floor]).
///
/// Round 4 (the agent heard itself): applied ONLY while the agent is quiet — the call never boosts while its voice is
/// audible (it lifted the residual echo 4× and Gemini took it for the customer). Values live in [CallTuning].
class MicBoost {
  static const double target = CallTuning.boostTarget; // speech level we aim for (RMS, 1.0 = full scale)
  static const double maxGain = CallTuning.boostMaxGain;
  static const double floor = CallTuning.boostFloor; // below this it is room noise: the gain doesn't adapt to it

  double _gain = 1.0;

  double get gain => _gain;

  Uint8List apply(Uint8List frame) {
    final rms = pcm16Rms(frame);
    if (rms >= floor) {
      final want = (target / rms).clamp(1.0, maxGain);
      // Down at once (no clipping when the voice gets loud), up slowly (~1 s) so noise isn't pumped between words.
      _gain = want < _gain ? want : _gain + (want - _gain) * 0.05;
    }
    if (_gain <= 1.01 || rms == 0) return frame;
    final src = ByteData.sublistView(frame);
    final out = ByteData(frame.length);
    const knee = 24576.0; // soft knee above ~75 % of full scale
    for (var i = 0; i + 1 < frame.length; i += 2) {
      var v = src.getInt16(i, Endian.little) * _gain;
      if (v > knee) v = knee + (v - knee) * 0.25;
      if (v < -knee) v = -knee + (v + knee) * 0.25;
      out.setInt16(i, v.clamp(-32767, 32767).round(), Endian.little);
    }
    return out.buffer.asUint8List();
  }
}
