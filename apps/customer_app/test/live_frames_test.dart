import 'dart:typed_data';

import 'package:chatflex_customer/src/features/voice/live/live_frames.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  RawFrame bgra(int width, int height, int grey) => RawFrame(
    width: width,
    height: height,
    planes: [
      Uint8List(width * height * 4)..fillRange(0, width * height * 4, grey),
    ],
    rowStrides: [width * 4],
    pixelStrides: [4],
    bgra: true,
    rotation: 90,
  );

  test('a camera frame is shrunk, turned upright and encoded small', () {
    final shrunk = shrinkFrame(bgra(1280, 720, 120));
    final image = img.decodeJpg(shrunk.jpeg)!;
    // 1280×720 landscape → 512 on the long side, then upright (portrait).
    expect(image.width, 288);
    expect(image.height, 512);
    expect(shrunk.jpeg.length, lessThan(40000));
  });

  test('the same scene is not a change, a new one is', () {
    final a = shrinkFrame(bgra(640, 480, 100)).print;
    final same = shrinkFrame(bgra(640, 480, 103)).print;
    final other = shrinkFrame(bgra(640, 480, 200)).print;
    expect(frameChange(a, same), lessThan(liveFrameChangeThreshold));
    expect(frameChange(a, other), greaterThan(liveFrameChangeThreshold));
    expect(frameChange(null, a), 255);
  });

  test('YUV frames from Android are read too', () {
    final y = Uint8List(64 * 48)..fillRange(0, 64 * 48, 128);
    final uv = Uint8List(32 * 24)..fillRange(0, 32 * 24, 128);
    final shrunk = shrinkFrame(
      RawFrame(
        width: 64,
        height: 48,
        planes: [y, uv, uv],
        rowStrides: [64, 32, 32],
        pixelStrides: [1, 1, 1],
        bgra: false,
        rotation: 0,
      ),
    );
    final image = img.decodeJpg(shrunk.jpeg)!;
    expect(image.width, 64);
    expect((image.getPixel(10, 10).r - 128).abs(), lessThan(8));
  });
}
