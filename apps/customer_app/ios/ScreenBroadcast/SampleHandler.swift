import CoreImage
import Foundation
import ReplayKit

/// «شارك الشاشة»: while the person shares their screen with the octopus,
/// about one small picture of the screen a second goes to the app through
/// the shared App Group folder. The app sends it to the voice chat, so the
/// octopus sees the screen and can guide them, even outside ChatFlex.
/// Nothing is recorded or kept: each picture replaces the last one.
final class SampleHandler: RPBroadcastSampleHandler {
  private let context = CIContext(options: [.cacheIntermediates: false])
  private var last = Date.distantPast
  private var lastPrint: [UInt8]?
  private var lastWritten = Date.distantPast

  override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
    ScreenFrames.setSharing(true)
  }

  override func broadcastFinished() {
    ScreenFrames.setSharing(false)
  }

  override func processSampleBuffer(
    _ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType
  ) {
    guard sampleBufferType == .video else { return }
    let now = Date()
    guard now.timeIntervalSince(last) >= 1 else { return }
    last = now
    guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    autoreleasepool {
      var image = CIImage(cvPixelBuffer: pixels)
      if let raw = CMGetAttachment(
        sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil)
        as? NSNumber,
        let orientation = CGImagePropertyOrientation(rawValue: raw.uint32Value)
      {
        image = image.oriented(orientation)
      }
      // 512 px on the long side, like the camera frames.
      let side = max(image.extent.width, image.extent.height)
      if side > 512 {
        let scale = 512 / side
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
      }
      let print = fingerprint(image)
      let changed = lastPrint.map { difference($0, print) >= 10 } ?? true
      // An unchanged screen is written now and then only, so the app can still
      // send it while the person talks.
      guard changed || now.timeIntervalSince(lastWritten) >= 2 else { return }
      guard
        let space = CGColorSpace(name: CGColorSpace.sRGB),
        let jpeg = context.jpegRepresentation(
          of: image, colorSpace: space,
          options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.6])
      else { return }
      if changed { lastPrint = print }
      lastWritten = now
      ScreenFrames.write(jpeg, changed: changed)
    }
  }

  /// A 16×16 grey thumbnail.
  private func fingerprint(_ image: CIImage) -> [UInt8] {
    let width: CGFloat = max(image.extent.width, 1)
    let height: CGFloat = max(image.extent.height, 1)
    let scale = CGAffineTransform(scaleX: 16 / width, y: 16 / height)
    let scaled = image.transformed(by: scale)
    var bytes = [UInt8](repeating: 0, count: 16 * 16 * 4)
    let bounds = CGRect(x: scaled.extent.minX, y: scaled.extent.minY, width: 16, height: 16)
    context.render(
      scaled, toBitmap: &bytes, rowBytes: 16 * 4, bounds: bounds,
      format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    var grey = [UInt8]()
    grey.reserveCapacity(16 * 16)
    var i = 0
    while i + 2 < bytes.count {
      let r = Int(bytes[i]) * 3
      let g = Int(bytes[i + 1]) * 6
      let b = Int(bytes[i + 2])
      grey.append(UInt8((r + g + b) / 10))
      i += 4
    }
    return grey
  }

  private func difference(_ a: [UInt8], _ b: [UInt8]) -> Double {
    guard a.count == b.count, !a.isEmpty else { return 255 }
    var sum = 0
    for i in 0..<a.count { sum += abs(Int(a[i]) - Int(b[i])) }
    return Double(sum) / Double(a.count)
  }
}
