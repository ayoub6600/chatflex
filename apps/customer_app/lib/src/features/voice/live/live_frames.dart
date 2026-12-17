import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// One camera frame copied out of the preview stream, so it can be shrunk
/// and encoded away from the UI thread.
class RawFrame {
  const RawFrame({
    required this.width,
    required this.height,
    required this.planes,
    required this.rowStrides,
    required this.pixelStrides,
    required this.bgra,
    required this.rotation,
    this.maxSide = liveFrameMaxSide,
  });

  final int width;
  final int height;

  /// BGRA: one plane. YUV 4:2:0: Y, U and V.
  final List<Uint8List> planes;
  final List<int> rowStrides;
  final List<int> pixelStrides;
  final bool bgra;

  /// Clockwise degrees that make the frame upright (the sensor angle).
  final int rotation;

  /// Longest side once shrunk: [liveSharpFrameMaxSide] when the person asked
  /// the octopus to read something.
  final int maxSide;
}

/// A shrunk frame ready to send, and a tiny grey print of it to tell
/// whether the scene changed since the last one sent.
class ShrunkFrame {
  const ShrunkFrame(this.jpeg, this.print);
  final Uint8List jpeg;
  final Uint8List print;
}

/// Longest side of a frame sent to the model. Small frames are what the
/// big assistants send: enough to read and recognise, cheap in tokens.
const liveFrameMaxSide = 512;

/// «اقرالي» / «ترجملي»: one sharper frame, so small print (a bill, a
/// medicine box, a sign) can be read word by word.
const liveSharpFrameMaxSide = 1024;

/// Shrinks a raw frame (nearest pixel, straight from the camera buffers) to
/// at most [RawFrame.maxSide], turns it upright and encodes a JPEG.
ShrunkFrame shrinkFrame(RawFrame frame) {
  final scale = math.max(
    1.0,
    math.max(frame.width, frame.height) / frame.maxSide,
  );
  final outW = (frame.width / scale).floor();
  final outH = (frame.height / scale).floor();
  var image = img.Image(width: outW, height: outH);
  for (var y = 0; y < outH; y++) {
    final sy = (y * scale).floor();
    for (var x = 0; x < outW; x++) {
      final sx = (x * scale).floor();
      if (frame.bgra) {
        final p = frame.planes[0];
        final o = sy * frame.rowStrides[0] + sx * 4;
        image.setPixelRgb(x, y, p[o + 2], p[o + 1], p[o]);
      } else {
        final yy = frame.planes[0][sy * frame.rowStrides[0] + sx];
        final uvo =
            (sy ~/ 2) * frame.rowStrides[1] + (sx ~/ 2) * frame.pixelStrides[1];
        final u = frame.planes[1][uvo] - 128;
        final v =
            frame.planes[2][(sy ~/ 2) * frame.rowStrides[2] +
                (sx ~/ 2) * frame.pixelStrides[2]] -
            128;
        image.setPixelRgb(
          x,
          y,
          (yy + 1.402 * v).round().clamp(0, 255),
          (yy - .344 * u - .714 * v).round().clamp(0, 255),
          (yy + 1.772 * u).round().clamp(0, 255),
        );
      }
    }
  }
  if (frame.rotation % 360 != 0) {
    image = img.copyRotate(image, angle: frame.rotation);
  }
  return ShrunkFrame(
    Uint8List.fromList(img.encodeJpg(image, quality: 70)),
    framePrint(image),
  );
}

/// A 16×16 grey thumbnail of [image].
Uint8List framePrint(img.Image image) {
  final small = img.copyResize(
    image,
    width: 16,
    height: 16,
    interpolation: img.Interpolation.average,
  );
  final out = Uint8List(256);
  for (var y = 0; y < 16; y++) {
    for (var x = 0; x < 16; x++) {
      final p = small.getPixel(x, y);
      out[y * 16 + x] = ((p.r * 3 + p.g * 6 + p.b) / 10).round();
    }
  }
  return out;
}

/// How different two prints are, 0 (same) to 255.
double frameChange(Uint8List? a, Uint8List b) {
  if (a == null || a.length != b.length) return 255;
  var sum = 0;
  for (var i = 0; i < a.length; i++) {
    sum += (a[i] - b[i]).abs();
  }
  return sum / a.length;
}

/// A scene counts as changed past this mean grey difference: hand shake
/// and noise stay under it, a new page or object goes over.
const liveFrameChangeThreshold = 10.0;
