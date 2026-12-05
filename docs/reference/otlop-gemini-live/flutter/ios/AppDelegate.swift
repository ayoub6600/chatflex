import Flutter
import UIKit
import GoogleMaps
import Vision
import WebKit
import AVFoundation
import webview_flutter_wkwebview

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GMSServices.provideAPIKey("REDACTED_GOOGLE_MAPS_KEY")
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = self.registrar(forPlugin: "OtlopCardOcr") {
      CardOcr.register(messenger: registrar.messenger())
    }
    if let registrar = self.registrar(forPlugin: "OtlopCardFill") {
      CardFillBridge.register(registrar: registrar)
    }
    if let registrar = self.registrar(forPlugin: "OtlopCallAudio") {
      CallAudio.register(messenger: registrar.messenger())
    }
    // «فريق أطلب يتصل» like a phone call: PushKit VoIP → CallKit (TeamCallKit.swift). Registered at every launch, also
    // when PushKit launched the app in the background.
    if let registrar = self.registrar(forPlugin: "OtlopTeamRing") {
      TeamCallKit.shared.start(messenger: registrar.messenger())
    }
    // «يا سيري، اطلب» (TeamCallIntent.swift): the request reaches Flutter, which starts the team call.
    if let registrar = self.registrar(forPlugin: "OtlopLaunchIntents") {
      LaunchIntents.register(messenger: registrar.messenger())
    }
    // «يا أطلب» inside the app: speech recognition + spoken prompts (VoiceWake.swift).
    if let registrar = self.registrar(forPlugin: "OtlopVoiceWake") {
      VoiceWake.register(messenger: registrar.messenger())
    }
    // «صوّر ريلز»: clips + music + filter + text rendered on the phone with AVFoundation (ReelEditor.swift).
    if let registrar = self.registrar(forPlugin: "OtlopReelEditor") {
      ReelEditor.register(messenger: registrar.messenger())
    }
    // «ريلز»: video sound follows the silent switch (video_player sets .playback, which ignores it). Never during a
    // team call: the call's own session wins.
    if let registrar = self.registrar(forPlugin: "OtlopReelsAudio") {
      let channel = FlutterMethodChannel(name: "otlop/reels_audio", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        if call.method == "ambient" {
          let session = AVAudioSession.sharedInstance()
          if session.category != .playAndRecord {
            try? session.setCategory(.ambient, mode: .moviePlayback, options: [])
            try? session.setActive(true)
          }
          result(nil)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// otlop://reels/{id} → the reel in the app; every other URL goes to the plugins as before (sign-in callbacks…).
  override func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    if url.scheme == "otlop", url.host == "reels", let id = url.pathComponents.dropFirst().first, !id.isEmpty {
      LaunchIntents.shared.requestReel(id)
      return true
    }
    return super.application(app, open: url, options: options)
  }
}

/// On-device text recognition for the card scanner (Apple Vision).
///
/// Camera frames arrive as raw BGRA pixels and are read in memory only: no
/// frame or photo is ever written to disk, uploaded or logged here. Only the
/// recognised text lines (with their position) go back to Dart.
final class CardOcr {
  private static let queue = DispatchQueue(label: "otlop.card-ocr", qos: .userInitiated)

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "otlop/card_ocr", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard let args = call.arguments as? [String: Any] else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "recognizeFrame":
        guard let data = (args["bytes"] as? FlutterStandardTypedData)?.data,
              let width = args["width"] as? Int, let height = args["height"] as? Int,
              let bytesPerRow = args["bytesPerRow"] as? Int,
              (args["format"] as? String) == "bgra8888",
              data.count >= bytesPerRow * height else {
          result(FlutterError(code: "bad_frame", message: "Unsupported frame", details: nil))
          return
        }
        let rotation = args["rotation"] as? Int ?? 90
        let roi = rect(args["roi"]) ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        queue.async {
          let outcome = recognizeFrame(data: data, width: width, height: height, bytesPerRow: bytesPerRow, rotation: rotation, roi: roi)
          DispatchQueue.main.async { result(outcome) }
        }
      case "recognizeFile":
        guard let path = args["path"] as? String else {
          result(FlutterError(code: "bad_file", message: "No file", details: nil))
          return
        }
        queue.async {
          let outcome = recognizeFile(path: path)
          DispatchQueue.main.async { result(outcome) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func rect(_ raw: Any?) -> CGRect? {
    guard let list = raw as? [NSNumber], list.count == 4 else { return nil }
    let r = CGRect(x: list[0].doubleValue, y: list[1].doubleValue, width: list[2].doubleValue, height: list[3].doubleValue)
    return r.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
  }

  private static func orientation(_ degrees: Int) -> CGImagePropertyOrientation {
    switch (degrees % 360 + 360) % 360 {
    case 90: return .right
    case 180: return .down
    case 270: return .left
    default: return .up
    }
  }

  private static func request(roi: CGRect?) -> VNRecognizeTextRequest {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    // Digits and names must be read as printed, never "corrected" into words.
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US"]
    request.minimumTextHeight = 0.02
    if let roi = roi {
      // Vision's region is normalised to the upright image with a lower-left origin.
      let widened = roi.insetBy(dx: -roi.width * 0.05, dy: -roi.height * 0.08).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
      request.regionOfInterest = CGRect(x: widened.minX, y: 1 - widened.maxY, width: widened.width, height: widened.height)
    }
    return request
  }

  /// Lines in the upright image, top-left origin, normalised to the WHOLE image.
  private static func lines(_ request: VNRecognizeTextRequest) -> [[String: Any]] {
    let roi = request.regionOfInterest
    return (request.results ?? []).compactMap { observation -> [String: Any]? in
      let candidates = observation.topCandidates(3)
      guard let best = candidates.first else { return nil }
      // Results are relative to the region of interest: map them back to the image.
      let b = observation.boundingBox
      let x = roi.minX + b.minX * roi.width
      let y = roi.minY + b.minY * roi.height
      let w = b.width * roi.width
      let h = b.height * roi.height
      return [
        "text": best.string,
        "conf": Double(best.confidence),
        "alts": candidates.dropFirst().map { $0.string },
        "box": [Double(x), Double(1 - y - h), Double(w), Double(h)],
      ]
    }
  }

  private static func recognizeFrame(data: Data, width: Int, height: Int, bytesPerRow: Int, rotation: Int, roi: CGRect) -> [String: Any] {
    var mutable = data
    return mutable.withUnsafeMutableBytes { raw -> [String: Any] in
      guard let base = raw.baseAddress else { return ["lines": []] }
      var buffer: CVPixelBuffer?
      let status = CVPixelBufferCreateWithBytes(nil, width, height, kCVPixelFormatType_32BGRA, base, bytesPerRow, nil, nil, nil, &buffer)
      guard status == kCVReturnSuccess, let pixels = buffer else { return ["lines": []] }
      let luma = averageLuma(base: base.assumingMemoryBound(to: UInt8.self), width: width, height: height, bytesPerRow: bytesPerRow, rotation: rotation, roi: roi)
      let req = request(roi: roi)
      let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation(rotation), options: [:])
      do {
        try handler.perform([req])
      } catch {
        return ["lines": [], "luma": luma]
      }
      return ["lines": lines(req), "luma": luma]
    }
  }

  /// Brightness of the card area (sampled), so the screen can suggest the torch.
  private static func averageLuma(base: UnsafeMutablePointer<UInt8>, width: Int, height: Int, bytesPerRow: Int, rotation: Int, roi: CGRect) -> Double {
    var total = 0.0
    var count = 0.0
    for i in 0..<16 {
      for j in 0..<10 {
        let ux = roi.minX + roi.width * (Double(i) + 0.5) / 16
        let uy = roi.minY + roi.height * (Double(j) + 0.5) / 10
        // Upright point -> buffer point.
        let bx: Double
        let by: Double
        switch (rotation % 360 + 360) % 360 {
        case 90: bx = uy; by = 1 - ux
        case 180: bx = 1 - ux; by = 1 - uy
        case 270: bx = 1 - uy; by = ux
        default: bx = ux; by = uy
        }
        let px = min(width - 1, max(0, Int(bx * Double(width))))
        let py = min(height - 1, max(0, Int(by * Double(height))))
        let p = base + py * bytesPerRow + px * 4
        total += 0.114 * Double(p[0]) + 0.587 * Double(p[1]) + 0.299 * Double(p[2])
        count += 1
      }
    }
    return count > 0 ? total / count : 0
  }

  private static func recognizeFile(path: String) -> [String: Any] {
    guard let image = UIImage(contentsOfFile: path), let cg = image.cgImage else { return ["lines": []] }
    let req = request(roi: nil)
    let handler = VNImageRequestHandler(cgImage: cg, orientation: fileOrientation(image.imageOrientation), options: [:])
    do {
      try handler.perform([req])
    } catch {
      return ["lines": []]
    }
    return ["lines": lines(req)]
  }

  private static func fileOrientation(_ o: UIImage.Orientation) -> CGImagePropertyOrientation {
    switch o {
    case .up: return .up
    case .down: return .down
    case .left: return .left
    case .right: return .right
    case .upMirrored: return .upMirrored
    case .downMirrored: return .downMirrored
    case .leftMirrored: return .leftMirrored
    case .rightMirrored: return .rightMirrored
    @unknown default: return .up
    }
  }
}

/// Smart Fill: puts one saved card into the bank's payment form in one tap.
///
/// The bank's card form lives in a cross-origin iframe, so the page around it
/// can never reach it. This host can: it installs a script into EVERY frame of
/// the payment web view (`forMainFrameOnly: false`, in an isolated content
/// world the page's own JavaScript cannot see); the script does nothing unless
/// the frame's own origin is on the exact allow-list and its own document has
/// the card-form fingerprint. Native code then delivers the card only to that
/// verified frame, only after the customer's tap, as call arguments (never in
/// a URL, storage, log or global), and forgets it. The CVV never enters here.
final class CardFillBridge: NSObject {
  static let shared = CardFillBridge()

  private var channel: FlutterMethodChannel?
  private var registrar: FlutterPluginRegistrar?
  private var sessions: [Int64: Session] = [:]

  private struct Origin: Equatable {
    let scheme: String, host: String, port: Int
    init?(_ raw: String) {
      guard let url = URL(string: raw), let scheme = url.scheme, let host = url.host else { return nil }
      self.scheme = scheme; self.host = host; self.port = url.port ?? (scheme == "https" ? 443 : 80)
    }
    init(_ origin: WKSecurityOrigin) {
      scheme = origin.protocol; host = origin.host
      port = origin.port != 0 ? origin.port : (origin.protocol == "https" ? 443 : 80)
    }
  }

  private final class Session: NSObject, WKScriptMessageHandler {
    let id: Int64
    let origins: [Origin]
    weak var owner: CardFillBridge?
    weak var webView: WKWebView?
    var ready: WKFrameInfo?
    /// The bank frame that last spoke (any step), and the one showing the one-time-code field.
    var last: WKFrameInfo?
    var otp: WKFrameInfo?

    init(id: Int64, origins: [Origin], owner: CardFillBridge) {
      self.id = id; self.origins = origins; self.owner = owner
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
      guard let body = message.body as? [String: Any], let kind = body["t"] as? String else { return }
      let origin = Origin(message.frameInfo.securityOrigin)
      // The issuer's one-time-code step lives in a nested https frame of its own origin (the gateway's 3-D Secure
      // frame). From such a frame only the OTP signals count, and that frame can only ever receive a code the
      // customer picked; card details go to the gateway's own approved origin and nowhere else.
      if (!origins.contains(origin)) {
        guard !message.frameInfo.isMainFrame, origin.scheme == "https" else { return }
        switch kind {
        case "otp": otp = message.frameInfo; owner?.emit(id, "otp")
        case "otp_gone": if otp?.securityOrigin.host == message.frameInfo.securityOrigin.host { otp = nil }; owner?.emit(id, "otp_gone")
        default: break
        }
        return
      }
      last = message.frameInfo
      switch kind {
      case "ready": ready = message.frameInfo; owner?.emit(id, "ready")
      case "gone": ready = nil; owner?.emit(id, "gone")
      case "otp": otp = message.frameInfo; owner?.emit(id, "otp")
      case "otp_gone": otp = nil; owner?.emit(id, "otp_gone")
      default: break
      }
    }
  }

  @available(iOS 14.0, *)
  private static let world = WKContentWorld.world(name: "otlop-card-fill")

  static func register(registrar: FlutterPluginRegistrar) {
    let bridge = CardFillBridge.shared
    bridge.registrar = registrar
    let channel = FlutterMethodChannel(name: "otlop/card_fill", binaryMessenger: registrar.messenger())
    bridge.channel = channel
    channel.setMethodCallHandler { call, result in bridge.handle(call, result) }
  }

  private func emit(_ id: Int64, _ state: String) {
    DispatchQueue.main.async { self.channel?.invokeMethod("state", arguments: ["webViewId": Int(id), "state": state]) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard #available(iOS 14.0, *), let args = call.arguments as? [String: Any],
          let id = (args["webViewId"] as? NSNumber)?.int64Value else {
      result(call.method == "dispose" ? nil : (call.method == "install" ? false : ["ok": false, "reason": "unsupported"]))
      return
    }
    switch call.method {
    case "install": result(install(id, args))
    case "fill": fill(id, args, result)
    case "otp": fillOtp(id, args, result)
    case "otpSubmit": submitOtp(id, result)
    case "dispose": dispose(id); result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  @available(iOS 14.0, *)
  private func install(_ id: Int64, _ args: [String: Any]) -> Bool {
    guard let script = args["script"] as? String, let raw = args["origins"] as? [String], !raw.isEmpty,
          let registrar = registrar,
          let webView = FWFWebViewFlutterWKWebViewExternalAPI.webView(forIdentifier: id, withPluginRegistrar: registrar) else { return false }
    let origins = raw.compactMap(Origin.init)
    guard origins.count == raw.count else { return false }
    dispose(id)
    let session = Session(id: id, origins: origins, owner: self)
    session.webView = webView
    let controller = webView.configuration.userContentController
    controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: CardFillBridge.world))
    controller.add(session, contentWorld: CardFillBridge.world, name: "otlopFill")
    sessions[id] = session
    return true
  }

  @available(iOS 14.0, *)
  private func fill(_ id: Int64, _ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let session = sessions[id], let webView = session.webView, let frame = session.ready,
          session.origins.contains(Origin(frame.securityOrigin)) else {
      result(["ok": false, "reason": "no_ready_frame"])
      return
    }
    var values: [String: Any] = [
      "pan": args["pan"] as? String ?? "", "exp": args["exp"] as? String ?? "",
      "name": args["name"] as? String ?? "", "terms": (args["terms"] as? Bool) ?? false,
    ]
    webView.callAsyncJavaScript("return window.__ofFill(pan, exp, name, terms);", arguments: values, in: frame, in: CardFillBridge.world) { outcome in
      values.removeAll()  // drop our copy of the card
      switch outcome {
      case .success(let value):
        // Hand back labels only, whatever the page context returned.
        let map = value as? [String: Any] ?? [:]
        var clean: [String: Any] = ["ok": (map["ok"] as? Bool) ?? false]
        for key in ["pan", "exp", "name", "terms", "reason"] { if let text = map[key] as? String { clean[key] = text } }
        result(clean)
      case .failure:
        result(["ok": false, "reason": "no_ready_frame"])
      }
    }
  }

  /// The SMS code the customer picked in the app's own box (iOS offers it there «From Messages»), typed into the
  /// bank's one-time-code field of the frame that showed it. Never presses Verify.
  @available(iOS 14.0, *)
  private func fillOtp(_ id: Int64, _ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let session = sessions[id], let webView = session.webView, let frame = session.otp ?? session.last,
          let code = args["code"] as? String, code.allSatisfy(\.isNumber), (4...8).contains(code.count) else {
      result(["ok": false, "reason": "no_frame"])
      return
    }
    webView.callAsyncJavaScript("return window.__ofOtp(code);", arguments: ["code": code], in: frame, in: CardFillBridge.world) { outcome in
      switch outcome {
      case .success(let value):
        let map = value as? [String: Any] ?? [:]
        result(["ok": (map["ok"] as? Bool) ?? false, "reason": (map["reason"] as? String) ?? ""])
      case .failure:
        result(["ok": false, "reason": "frame_failed"])
      }
    }
  }

  /// The customer tapped «تأكيد الدفع» in the app's code bar: press the bank's own Verify button of the OTP frame.
  @available(iOS 14.0, *)
  private func submitOtp(_ id: Int64, _ result: @escaping FlutterResult) {
    guard let session = sessions[id], let webView = session.webView, let frame = session.otp ?? session.last else {
      result(["ok": false, "reason": "no_frame"])
      return
    }
    webView.callAsyncJavaScript("return window.__ofOtpSubmit();", arguments: [:], in: frame, in: CardFillBridge.world) { outcome in
      if case .success(let value) = outcome, let map = value as? [String: Any] {
        result(["ok": (map["ok"] as? Bool) ?? false, "reason": (map["reason"] as? String) ?? ""])
      } else {
        result(["ok": false, "reason": "frame_failed"])
      }
    }
  }

  private func dispose(_ id: Int64) {
    guard let session = sessions.removeValue(forKey: id) else { return }
    if #available(iOS 14.0, *), let webView = session.webView {
      webView.configuration.userContentController.removeScriptMessageHandler(forName: "otlopFill", contentWorld: CardFillBridge.world)
    }
  }
}

/// «فريق دعم أطلب» live call audio (see lib/app/support_assistant/call_audio.dart).
///
/// One AVAudioEngine with voice processing (Apple's echo canceller + noise
/// suppression) both records the customer (16 kHz mono PCM16, sent to Dart
/// frame by frame) and plays the agent (24 kHz mono PCM16 from Dart). Because
/// the agent is played through the SAME voice-processing unit, the echo
/// canceller removes it from the mic, so the customer can interrupt by simply
/// speaking, even on the loudspeaker. Session: playAndRecord / voiceChat with
/// Bluetooth; UIBackgroundModes `audio` keeps the call alive in the background.
///
/// Start order matters for the ringback (the first sounds of a call): the session
/// is configured AND routed (loudspeaker override) BEFORE the engine is built and
/// the observers are in place before it starts. Overriding the route after
/// `engine.start()` (the old order) makes iOS post a configuration change that
/// stops the engine a moment later, dropping the ring already scheduled on the
/// player (and, if the notice came before the observer, leaving it stopped until
/// the agent's first words restarted nothing). `play` also restarts a stopped
/// engine instead of silently dropping the audio.
///
/// Recording (Team calls v2: every call, `startRecording(path)`; `stopRecording` closes
/// one file while the call goes on): one mono AAC-LC 16 kHz ~24 kbps .m4a = the
/// echo-cancelled mic + the voice the player node really rendered (a tap on the
/// player, 24 → 16 kHz), summed on the mic timeline through a bounded 1 s buffer,
/// so the two never drift; audio dropped by a barge-in flush was never rendered,
/// so it is never recorded. `stop` returns the file's path. A recording failure
/// never stops the call. Nothing is stored otherwise.
///
/// Echo (round 4, owner 2026-11-29: the agent heard its own «أهلا» and stopped; ported from Goal Master): the call
/// starts on the EARPIECE with the proximity sensor on (screen dark at the ear), the loudspeaker one tap away; voice
/// processing is never bypassed (+ Apple's voice AGC) and is switched on again whenever a route change / interruption
/// restarted the engine without it; every route is reported to Dart ({type: route, speaker, earpiece}) for the
/// adaptive echo gate (lib/app/support_assistant/call_quality.dart).
final class CallAudio: NSObject, FlutterStreamHandler {
  static let shared = CallAudio()

  private var sink: FlutterEventSink?
  private var engine: AVAudioEngine?
  private var player: AVAudioPlayerNode?
  /// Restaurant room tone under the voice — a second node on the SAME engine, so the echo canceller hears it too.
  private var ambience: AVAudioPlayerNode?
  private var ambienceBuffer: AVAudioPCMBuffer?
  /// The ringback as one looping buffer (one ring + its pause) on its own node of the SAME engine: a route change that
  /// restarts the engine drops whatever was scheduled, so restart() schedules the loop again and the rings never go
  /// silent (build 36: «الرنين في البداية ما اشتغلش»; ported from FaceCar b21d0bf).
  private var ringer: AVAudioPlayerNode?
  private var ringBuffer: AVAudioPCMBuffer?
  private var converter: AVAudioConverter?
  private var tapFormat: AVAudioFormat?
  private var speaker = false
  private var observers: [NSObjectProtocol] = []
  private let micFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
  private let playFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!

  // ---- recording (all touched on recQueue only)
  private let recQueue = DispatchQueue(label: "otlop.call-audio.recording")
  private var recFile: AVAudioFile?
  private var recPath: String?
  private var recWrote = false
  private var muted = false
  private var played = [Int16]() // rendered voice at 16 kHz, waiting for the mic timeline (≤ 1 s)
  private var playedHead = 0
  private var carry = [Float]() // 24 kHz samples not yet resampled (fewer than 3)
  private var prev: Float = 0
  private static let playedMax = 16000
  /// Read on the audio threads without the queue (a stale read only costs one buffer): no copies when not recording.
  private var recActive = false

  static func register(messenger: FlutterBinaryMessenger) {
    let methods = FlutterMethodChannel(name: "otlop/call_audio", binaryMessenger: messenger)
    let events = FlutterEventChannel(name: "otlop/call_audio/events", binaryMessenger: messenger)
    events.setStreamHandler(shared)
    methods.setMethodCallHandler { call, result in shared.handle(call, result) }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "start":
      // A team call answered on the CallKit screen: CallKit activates the session (didActivate) — the engine starts
      // after that, never before (an app in the background cannot activate it itself). Otherwise at once.
      // A call placed / answered in the app: CallKit keeps it (and its audio) alive outside the app.
      TeamCallKit.shared.startInAppCall(name: args["text"] as? String ?? "")
      TeamCallKit.shared.whenAudioReady { [weak self] in
        guard let self = self else { return }
        do {
          try self.start(speaker: args["speaker"] as? Bool ?? false)
          result(nil)
        } catch {
          _ = self.stop()
          TeamCallKit.shared.endInAppCall()
          result(FlutterError(code: "audio_start", message: "\(error)", details: nil))
        }
      }
    case "play":
      if let data = (args["bytes"] as? FlutterStandardTypedData)?.data { play(data) }
      result(nil)
    case "flush":
      flush()
      result(nil)
    case "setAmbience":
      if let data = (args["bytes"] as? FlutterStandardTypedData)?.data {
        setAmbience(data, gain: (args["gain"] as? NSNumber)?.floatValue ?? 0.04)
      }
      result(nil)
    case "stopAmbience":
      ambienceBuffer = nil
      ambience?.stop()
      result(nil)
    case "startRing":
      if let data = (args["bytes"] as? FlutterStandardTypedData)?.data { startRing(data) }
      result(nil)
    case "stopRing":
      stopRing()
      result(nil)
    case "setSpeaker":
      speaker = args["on"] as? Bool ?? false
      applyRoute(force: true)
      emitRoute()
      result(nil)
    case "startRecording":
      let path = args["path"] as? String ?? ""
      result(engine != nil && !path.isEmpty && startRecording(path: path))
    case "stopRecording":
      // One file ends (a transfer: the next agent's part starts its own), the call audio goes on.
      result(finishRecording())
    case "setMuted":
      let on = args["on"] as? Bool ?? false
      recQueue.async { self.muted = on }
      result(nil)
    case "stop":
      let path = stop()
      TeamCallKit.shared.endInAppCall()
      result(path)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func configureSession() throws {
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth])
    try? session.setPreferredIOBufferDuration(0.02)
    if TeamCallKit.shared.ownsAudio {
      try? session.setActive(true) // CallKit already activated it (or will): never fail the call over it
    } else {
      try session.setActive(true)
    }
  }

  private func start(speaker: Bool) throws {
    _ = stop()
    self.speaker = speaker
    try configureSession()
    // Route BEFORE the engine exists (see the class comment): the route change it causes cannot stop a running engine.
    applyRoute(force: false)

    let engine = AVAudioEngine()
    let input = engine.inputNode
    // Before the graph is built and the engine starts: enabling it later leaves the mic without echo cancellation.
    try input.setVoiceProcessingEnabled(true)
    configureVoiceProcessing(input)
    let player = AVAudioPlayerNode()
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: playFormat)
    let ambience = AVAudioPlayerNode()
    engine.attach(ambience)
    engine.connect(ambience, to: engine.mainMixerNode, format: playFormat)
    let ringer = AVAudioPlayerNode()
    engine.attach(ringer)
    engine.connect(ringer, to: engine.mainMixerNode, format: playFormat)

    let inFormat = input.outputFormat(forBus: 0)
    guard inFormat.sampleRate > 0, inFormat.channelCount > 0, let converter = AVAudioConverter(from: inFormat, to: micFormat) else {
      throw NSError(domain: "CallAudio", code: 1, userInfo: [NSLocalizedDescriptionKey: "No usable microphone format"])
    }
    converter.downmix = true
    self.converter = converter
    input.installTap(onBus: 0, bufferSize: 2048, format: inFormat) { [weak self] buffer, _ in
      self?.send(buffer)
    }
    tapFormat = inFormat
    // What the player really rendered (voice, rings, clicks) — used only while a recording is on.
    player.installTap(onBus: 0, bufferSize: 2400, format: nil) { [weak self] buffer, _ in
      self?.rendered(buffer)
    }
    self.engine = engine
    self.player = player
    self.ambience = ambience
    self.ringer = ringer
    observe(session: AVAudioSession.sharedInstance(), engine: engine)
    engine.prepare()
    try engine.start()
    player.play()
    NSLog("[CallAudio] started: voice processing %@, route %@", input.isVoiceProcessingEnabled ? "on" : "OFF",
          AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ","))
    emitRoute()
  }

  /// Echo cancellation on and never bypassed, with Apple's voice AGC (lifts a quiet voice on the earpiece too).
  private func configureVoiceProcessing(_ input: AVAudioInputNode) {
    input.isVoiceProcessingBypassed = false
    input.isVoiceProcessingAGCEnabled = true
  }

  /// Tells Dart the real route (the echo gate is stricter on the loudspeaker) and keeps the proximity sensor on only
  /// while the voice is at the ear (earpiece): the screen goes dark against the cheek, like a phone call.
  private func emitRoute() {
    let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
    let loud = outputs.contains { $0.portType == .builtInSpeaker }
    let ear = outputs.contains { $0.portType == .builtInReceiver }
    let on = engine != nil
    DispatchQueue.main.async {
      UIDevice.current.isProximityMonitoringEnabled = ear && on
    }
    emit(["type": "route", "speaker": loud, "earpiece": ear])
  }

  private func observe(session: AVAudioSession, engine: AVAudioEngine) {
    let center = NotificationCenter.default
    observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] note in
      guard let self = self, let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
      if type == .began {
        self.emit(["type": "interrupted"])
      } else {
        self.restart()
        self.emit(["type": "resumed"])
      }
    })
    // A route change (headset, Bluetooth, speaker) — or another player in the app (audioplayers) switching the shared
    // session's category — stops the engine: put the call session back and start it again.
    observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
      self?.restart()
      self?.emitRoute()
    })
    // Headset in/out, Bluetooth, the speaker override: the echo gate and the proximity sensor follow the real output.
    observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] _ in
      self?.emitRoute()
    })
    // Back in the app after the call ran in the background: an interruption whose end was never posted (another app's
    // audio, Siri) may have left the engine stopped — start it again so both voices come back.
    observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
      guard let self = self, let engine = self.engine, !engine.isRunning else { return }
      if self.restart() { self.emit(["type": "resumed"]) }
    })
  }

  @discardableResult
  private func restart() -> Bool {
    guard let engine = engine, let player = player else { return false }
    let session = AVAudioSession.sharedInstance()
    if session.category != .playAndRecord || session.mode != .voiceChat {
      try? configureSession()
    } else {
      try? session.setActive(true)
    }
    if !engine.isRunning {
      let input = engine.inputNode
      // Voice processing must still be on after the route change / interruption (only settable while stopped).
      if !input.isVoiceProcessingEnabled {
        NSLog("[CallAudio] voice processing was off after a restart: enabling it again")
        try? input.setVoiceProcessingEnabled(true)
      }
      configureVoiceProcessing(input)
      // A new route may bring a new mic format (Bluetooth HFP is 16 kHz): the tap and the converter follow it.
      let inFormat = input.outputFormat(forBus: 0)
      if inFormat.sampleRate > 0, inFormat.channelCount > 0, tapFormat.map({ $0 != inFormat }) ?? true,
         let converter = AVAudioConverter(from: inFormat, to: micFormat) {
        converter.downmix = true
        input.removeTap(onBus: 0)
        self.converter = converter
        input.installTap(onBus: 0, bufferSize: 2048, format: inFormat) { [weak self] buffer, _ in
          self?.send(buffer)
        }
        tapFormat = inFormat
      }
      engine.prepare()
      try? engine.start()
    }
    guard engine.isRunning else { return false }
    if !player.isPlaying { player.play() }
    // The loops are scheduled again every time: a stopped engine dropped them even if a node still says it plays.
    if let ambience = ambience, let loop = ambienceBuffer {
      ambience.stop()
      ambience.scheduleBuffer(loop, at: nil, options: .loops, completionHandler: nil)
      ambience.play()
    }
    if let ringer = ringer, let loop = ringBuffer {
      ringer.stop()
      ringer.scheduleBuffer(loop, at: nil, options: .loops, completionHandler: nil)
      ringer.play()
    }
    applyRoute(force: false)
    return true
  }

  private func startRing(_ data: Data) {
    guard let loop = floatBuffer(data) else { return }
    ringBuffer = loop
    guard let ringer = ringer else { return }
    if engine?.isRunning != true {
      restart() // schedules the loop itself
      return
    }
    ringer.stop()
    ringer.scheduleBuffer(loop, at: nil, options: .loops, completionHandler: nil)
    ringer.play()
  }

  private func stopRing() {
    ringBuffer = nil
    ringer?.stop()
  }

  private func setAmbience(_ data: Data, gain: Float) {
    guard let ambience = ambience, engine?.isRunning == true || restart(), let loop = floatBuffer(data) else { return }
    ambience.stop()
    ambienceBuffer = loop
    ambience.volume = max(0, min(1, gain))
    ambience.scheduleBuffer(loop, at: nil, options: .loops, completionHandler: nil)
    ambience.play()
  }

  /// 24 kHz mono PCM16 little-endian → a float buffer in the engine's playback format.
  private func floatBuffer(_ data: Data) -> AVAudioPCMBuffer? {
    let n = data.count / 2
    guard n > 0, let buffer = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(n)),
          let dst = buffer.floatChannelData?[0] else { return nil }
    buffer.frameLength = AVAudioFrameCount(n)
    data.withUnsafeBytes { raw in
      for i in 0..<n {
        dst[i] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768
      }
    }
    return buffer
  }

  private func applyRoute(force: Bool) {
    let session = AVAudioSession.sharedInstance()
    if speaker && !force {
      // A headset or Bluetooth device in use wins over the default loudspeaker.
      let external: [AVAudioSession.Port] = [.headphones, .bluetoothHFP, .bluetoothA2DP, .bluetoothLE, .usbAudio, .carAudio]
      if session.currentRoute.outputs.contains(where: { external.contains($0.portType) }) { return }
    }
    let wanted: AVAudioSession.PortOverride = speaker ? .speaker : .none
    let onSpeaker = session.currentRoute.outputs.contains(where: { $0.portType == .builtInSpeaker })
    // Re-applying the same override still posts a route change (and stops the engine): only change what differs.
    if !force && (speaker == onSpeaker) { return }
    try? session.overrideOutputAudioPort(wanted)
  }

  private func send(_ buffer: AVAudioPCMBuffer) {
    guard let converter = converter, buffer.frameLength > 0 else { return }
    let ratio = micFormat.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 32)
    guard let out = AVAudioPCMBuffer(pcmFormat: micFormat, frameCapacity: capacity) else { return }
    var fed = false
    var error: NSError?
    let status = converter.convert(to: out, error: &error) { _, inputStatus in
      if fed {
        inputStatus.pointee = .noDataNow
        return nil
      }
      fed = true
      inputStatus.pointee = .haveData
      return buffer
    }
    guard status != .error, out.frameLength > 0, let channel = out.int16ChannelData else { return }
    let data = Data(bytes: channel[0], count: Int(out.frameLength) * 2)
    recordMic(data)
    DispatchQueue.main.async { [weak self] in
      self?.sink?(FlutterStandardTypedData(bytes: data))
    }
  }

  private func play(_ data: Data) {
    guard let player = player, let buffer = floatBuffer(data) else { return }
    if engine?.isRunning != true && !restart() {
      emit(["type": "error", "message": "play dropped: engine not running"])
      return
    }
    player.scheduleBuffer(buffer, completionHandler: nil)
    if !player.isPlaying { player.play() }
  }

  private func flush() {
    guard let player = player else { return }
    player.stop() // drops everything scheduled: never rendered, so never recorded
    if engine?.isRunning == true { player.play() }
  }

  private func emit(_ event: [String: Any]) {
    sink?(event)
  }

  // ---------------------------------------------------------------- recording

  private func startRecording(path: String) -> Bool {
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.removeItem(at: url)
    var dir = url.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    // A recording waits here only until it is uploaded: never in an iCloud/iTunes backup of the phone.
    var noBackup = URLResourceValues()
    noBackup.isExcludedFromBackup = true
    try? dir.setResourceValues(noBackup)
    var settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: 16000,
      AVNumberOfChannelsKey: 1,
      AVEncoderBitRateKey: 24000,
    ]
    var file: AVAudioFile?
    do {
      file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
    } catch {
      // Some devices refuse the exact bit rate: let the encoder pick one.
      settings.removeValue(forKey: AVEncoderBitRateKey)
      file = try? AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
    }
    guard let opened = file else {
      try? FileManager.default.removeItem(at: url)
      return false
    }
    recQueue.sync {
      self.recFile = opened
      self.recPath = path
      self.recWrote = false
      self.played.removeAll(keepingCapacity: true)
      self.playedHead = 0
      self.carry.removeAll()
      self.prev = 0
    }
    recActive = true
    return true
  }

  /// Player tap (render thread): 24 kHz float → 16 kHz, appended to the bounded played buffer.
  private func rendered(_ buffer: AVAudioPCMBuffer) {
    guard recActive, buffer.frameLength > 0, buffer.format.sampleRate == 24000, let src = buffer.floatChannelData?[0] else { return }
    let samples = Array(UnsafeBufferPointer(start: src, count: Int(buffer.frameLength)))
    recQueue.async {
      guard self.recFile != nil else { return }
      var input = self.carry
      input.append(contentsOf: samples)
      var i = 0
      while i + 3 <= input.count {
        let a = input[i], b = input[i + 1], c = input[i + 2]
        self.pushPlayed((self.prev + 2 * a + b) / 4) // 3 → 2 with a light low-pass
        self.pushPlayed((b + c) / 2)
        self.prev = c
        i += 3
      }
      self.carry = Array(input[i...])
    }
  }

  private func pushPlayed(_ v: Float) {
    let s = Int16(max(-32768, min(32767, (v * 32767).rounded())))
    played.append(s)
    let waiting = played.count - playedHead
    if waiting > CallAudio.playedMax { playedHead += waiting - CallAudio.playedMax } // the mic stalled: drop the oldest
    if playedHead > 32000 { // compact now and then
      played.removeFirst(playedHead)
      playedHead = 0
    }
  }

  /// Mic (16 kHz PCM16, after echo cancellation) + the matching rendered voice → the file.
  private func recordMic(_ data: Data) {
    guard recActive else { return }
    recQueue.async {
      guard let file = self.recFile else { return }
      let n = data.count / 2
      guard n > 0, let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(n)),
            let dst = buf.int16ChannelData?[0] else { return }
      buf.frameLength = AVAudioFrameCount(n)
      data.withUnsafeBytes { raw in
        for i in 0..<n {
          let mic = self.muted ? 0 : Int32(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)))
          var voice: Int32 = 0
          if self.playedHead < self.played.count {
            voice = Int32(self.played[self.playedHead])
            self.playedHead += 1
          }
          dst[i] = Int16(max(-32768, min(32767, mic + voice)))
        }
      }
      do {
        try file.write(from: buf)
        self.recWrote = true
      } catch {
        // A failed write ends the recording, never the call.
        self.recFile = nil
        if let p = self.recPath { try? FileManager.default.removeItem(atPath: p) }
        self.recPath = nil
      }
    }
  }

  /// Closes the file (AVAudioFile finalises on release) and returns its path, or nil.
  private func finishRecording() -> String? {
    recActive = false
    return recQueue.sync { () -> String? in
      muted = false
      guard let file = recFile, let path = recPath else { return nil }
      if #available(iOS 18.0, *) { file.close() }
      recFile = nil
      recPath = nil
      played.removeAll()
      playedHead = 0
      carry.removeAll()
      if !recWrote {
        try? FileManager.default.removeItem(atPath: path)
        return nil
      }
      return path
    }
  }

  private func stop() -> String? {
    observers.forEach { NotificationCenter.default.removeObserver($0) }
    observers.removeAll()
    guard let engine = engine else { return finishRecording() }
    engine.inputNode.removeTap(onBus: 0)
    player?.removeTap(onBus: 0)
    player?.stop()
    ambience?.stop()
    ambience = nil
    ambienceBuffer = nil
    ringer?.stop()
    ringer = nil
    ringBuffer = nil
    engine.stop()
    try? engine.inputNode.setVoiceProcessingEnabled(false)
    self.engine = nil
    player = nil
    converter = nil
    tapFormat = nil
    DispatchQueue.main.async { UIDevice.current.isProximityMonitoringEnabled = false }
    let path = finishRecording()
    // a CallKit call: CallKit deactivates the session when the call ends (TeamRingNative.end right after this)
    if !TeamCallKit.shared.ownsAudio {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    return path
  }
}
