import AVFoundation
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    PushBridge.shared.registered(deviceToken)
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    PushBridge.shared.failed()
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChatFlexPush") {
      PushBridge.shared.attach(to: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChatFlexCallAudio") {
      CallAudio.shared.attach(to: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChatFlexScreenShare") {
      ScreenShare.shared.attach(to: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChatFlexImagePaste") {
      ImagePaste.shared.attach(to: registrar)
    }
  }
}

/// Apple push notifications without Firebase: asks permission, hands the
/// device token to Dart, shows banners while the app is open, and tells Dart
/// when a notification was tapped.
final class PushBridge: NSObject, UNUserNotificationCenterDelegate {
  static let shared = PushBridge()

  private var channel: FlutterMethodChannel?
  private var pendingToken: FlutterResult?
  private var tappedBeforeDart: [String: Any]?

  func attach(to registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "chatflex/push", binaryMessenger: registrar.messenger())
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(nil) }
      switch call.method {
      case "register":
        self.register(result)
      case "takeTapped":
        result(self.tappedBeforeDart)
        self.tappedBeforeDart = nil
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    UNUserNotificationCenter.current().delegate = self
  }

  private func register(_ result: @escaping FlutterResult) {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) {
      granted, _ in
      DispatchQueue.main.async {
        guard granted else { return result(nil) }
        self.pendingToken?(nil)
        self.pendingToken = result
        UIApplication.shared.registerForRemoteNotifications()
      }
    }
  }

  func registered(_ deviceToken: Data) {
    pendingToken?(deviceToken.map { String(format: "%02x", $0) }.joined())
    pendingToken = nil
  }

  func failed() {
    pendingToken?(nil)
    pendingToken = nil
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    var data: [String: Any] = [:]
    for (key, value) in response.notification.request.content.userInfo {
      if let key = key as? String, key != "aps" { data[key] = value }
    }
    // Dart may not be listening yet when a tap starts the app; it asks later.
    tappedBeforeDart = data
    channel?.invokeMethod("tapped", arguments: data)
    completionHandler()
  }
}

/// Pasting a copied picture into the chat's message box. Flutter's text field
/// refuses anything but text, so the keyboard's «Paste from Screenshots» and
/// the menu's Paste did nothing. This wraps the field's two paste methods:
/// a copied picture goes to Dart, and text still pastes the usual way.
final class ImagePaste {
  static let shared = ImagePaste()

  /// The message box has the focus; every other field keeps Flutter's paste.
  private var active = false
  private var installed = false
  private var channel: FlutterMethodChannel?
  private static let maxSide: CGFloat = 1600

  func attach(to registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "chatflex/image_paste", binaryMessenger: registrar.messenger())
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(nil) }
      switch call.method {
      case "setActive":
        self.active = call.arguments as? Bool ?? false
        result(nil)
      case "hasImage":
        result(UIPasteboard.general.hasImages)
      case "read":
        self.load { result($0) }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    install()
  }

  private func install() {
    guard !installed, let field = NSClassFromString("FlutterTextInputView") else { return }
    let canPerform = #selector(UIResponder.canPerformAction(_:withSender:))
    let paste = #selector(UIResponderStandardEditActions.paste(_:))
    guard let canPerformMethod = class_getInstanceMethod(field, canPerform),
      let pasteMethod = class_getInstanceMethod(field, paste)
    else { return }
    installed = true

    typealias CanPerform = @convention(c) (AnyObject, Selector, Selector, AnyObject?) -> Bool
    let originalCanPerform = unsafeBitCast(
      method_getImplementation(canPerformMethod), to: CanPerform.self)
    let newCanPerform: @convention(block) (AnyObject, Selector, AnyObject?) -> Bool = {
      [weak self] view, action, sender in
      if action == paste, self?.active == true, UIPasteboard.general.hasImages { return true }
      return originalCanPerform(view, canPerform, action, sender)
    }
    class_replaceMethod(
      field, canPerform, imp_implementationWithBlock(newCanPerform),
      method_getTypeEncoding(canPerformMethod))

    typealias Paste = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
    let originalPaste = unsafeBitCast(method_getImplementation(pasteMethod), to: Paste.self)
    let newPaste: @convention(block) (AnyObject, AnyObject?) -> Void = {
      [weak self] view, sender in
      guard let self = self, self.active, self.holdsPicture() else {
        return originalPaste(view, paste, sender)
      }
      self.channel?.invokeMethod("pasting", arguments: nil)
      self.load { self.channel?.invokeMethod("pasted", arguments: $0) }
    }
    class_replaceMethod(
      field, paste, imp_implementationWithBlock(newPaste), method_getTypeEncoding(pasteMethod))
  }

  /// A picture, and not writing that merely carries one (as Word and Notes
  /// copy it). Safari copies a picture together with its link: that counts.
  private func holdsPicture() -> Bool {
    let board = UIPasteboard.general
    guard board.hasImages else { return false }
    guard board.hasStrings, !board.hasURLs, let text = board.string else { return true }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty
      || (trimmed.hasPrefix("http") && trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil)
  }

  /// Loads and shrinks the picture away from the main thread; nil when it can't.
  private func load(_ done: @escaping (FlutterStandardTypedData?) -> Void) {
    let provider = UIPasteboard.general.itemProviders.first {
      $0.canLoadObject(ofClass: UIImage.self)
    }
    guard let provider = provider else { return done(nil) }
    provider.loadObject(ofClass: UIImage.self) { object, _ in
      let jpeg = (object as? UIImage).flatMap(Self.shrink)
      DispatchQueue.main.async { done(jpeg.map { FlutterStandardTypedData(bytes: $0) }) }
    }
  }

  private static func shrink(_ image: UIImage) -> Data? {
    let pixels = CGSize(
      width: image.size.width * image.scale, height: image.size.height * image.scale)
    guard pixels.width > 0, pixels.height > 0 else { return nil }
    let ratio = min(1, maxSide / max(pixels.width, pixels.height))
    let size = CGSize(
      width: max(1, (pixels.width * ratio).rounded()),
      height: max(1, (pixels.height * ratio).rounded()))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: size, format: format).jpegData(
      withCompressionQuality: 0.82
    ) { context in
      // JPEG has no transparency: see-through parts turn white, not black.
      UIColor.white.setFill()
      context.fill(CGRect(origin: .zero, size: size))
      image.draw(in: CGRect(origin: .zero, size: size))
    }
  }
}

/// The Gemini Live call's audio (ported from the owner's Otlop app). ONE
/// voice-processing unit records the mic (16 kHz mono PCM16, with Apple's echo
/// cancellation and noise suppression) and plays the octopus (24 kHz mono
/// PCM16), so the echo canceller hears exactly what is played and the customer
/// can interrupt by speaking, even on the loudspeaker.
final class CallAudio: NSObject, FlutterStreamHandler {
  static let shared = CallAudio()

  private var sink: FlutterEventSink?
  private var engine: AVAudioEngine?
  private var player: AVAudioPlayerNode?
  private var converter: AVAudioConverter?
  private var tapFormat: AVAudioFormat?
  private var speaker = true
  private var observers: [NSObjectProtocol] = []
  private let micFormat = AVAudioFormat(
    commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
  private let playFormat = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!

  func attach(to registrar: FlutterPluginRegistrar) {
    let methods = FlutterMethodChannel(
      name: "chatflex/call_audio", binaryMessenger: registrar.messenger())
    let events = FlutterEventChannel(
      name: "chatflex/call_audio/events", binaryMessenger: registrar.messenger())
    events.setStreamHandler(self)
    methods.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result) ?? result(nil)
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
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
      do {
        try start(speaker: args["speaker"] as? Bool ?? true)
        result(nil)
      } catch {
        stop()
        result(FlutterError(code: "audio_start", message: "\(error)", details: nil))
      }
    case "play":
      if let data = (args["bytes"] as? FlutterStandardTypedData)?.data { play(data) }
      result(nil)
    case "flush":
      flush()
      result(nil)
    case "setSpeaker":
      speaker = args["on"] as? Bool ?? true
      applyRoute(force: true)
      emitRoute()
      result(nil)
    case "stop":
      stop()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func configureSession() throws {
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth])
    try? session.setPreferredIOBufferDuration(0.02)
    try session.setActive(true)
  }

  private func start(speaker: Bool) throws {
    stop()
    self.speaker = speaker
    try configureSession()
    // Route before the engine exists: the route change it causes can't stop a running engine.
    applyRoute(force: false)

    let engine = AVAudioEngine()
    let input = engine.inputNode
    // Before the graph is built and the engine starts: enabling it later leaves the mic without echo cancellation.
    try input.setVoiceProcessingEnabled(true)
    configureVoiceProcessing(input)
    let player = AVAudioPlayerNode()
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: playFormat)

    let inFormat = input.outputFormat(forBus: 0)
    guard inFormat.sampleRate > 0, inFormat.channelCount > 0,
      let converter = AVAudioConverter(from: inFormat, to: micFormat)
    else {
      throw NSError(
        domain: "CallAudio", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "No usable microphone format"])
    }
    converter.downmix = true
    self.converter = converter
    input.installTap(onBus: 0, bufferSize: 2048, format: inFormat) { [weak self] buffer, _ in
      self?.send(buffer)
    }
    tapFormat = inFormat
    self.engine = engine
    self.player = player
    observe(session: AVAudioSession.sharedInstance(), engine: engine)
    engine.prepare()
    try engine.start()
    player.play()
    // Turning on voice processing rebuilds the audio unit and can drop the
    // loudspeaker override, leaving the octopus whispering in the earpiece.
    applyRoute(force: false)
    emitRoute()
  }

  /// Echo cancellation on and never bypassed, with Apple's voice gain control.
  private func configureVoiceProcessing(_ input: AVAudioInputNode) {
    input.isVoiceProcessingBypassed = false
    input.isVoiceProcessingAGCEnabled = true
  }

  private func emitRoute() {
    let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
    let loud = outputs.contains { $0.portType == .builtInSpeaker }
    let ear = outputs.contains { $0.portType == .builtInReceiver }
    let on = engine != nil
    DispatchQueue.main.async {
      UIDevice.current.isProximityMonitoringEnabled = ear && on
    }
    emit(["type": "route", "speaker": loud])
  }

  private func observe(session: AVAudioSession, engine: AVAudioEngine) {
    let center = NotificationCenter.default
    observers.append(
      center.addObserver(
        forName: AVAudioSession.interruptionNotification, object: session, queue: .main
      ) { [weak self] note in
        guard let self = self,
          let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: raw)
        else { return }
        if type == .began {
          self.emit(["type": "interrupted"])
        } else {
          self.restart()
          self.emit(["type": "resumed"])
        }
      })
    // A route change (headset, Bluetooth) or another player switching the shared session stops the engine.
    observers.append(
      center.addObserver(
        forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
      ) { [weak self] _ in
        self?.restart()
        self?.emitRoute()
      })
    observers.append(
      center.addObserver(
        forName: AVAudioSession.routeChangeNotification, object: session, queue: .main
      ) { [weak self] _ in
        guard let self = self else { return }
        // Back to the loudspeaker whenever iOS falls to the earpiece on its own
        // (a headset or Bluetooth device is left alone by applyRoute).
        if self.speaker && self.engine != nil
          && AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: {
            $0.portType == .builtInReceiver
          })
        {
          self.applyRoute(force: false)
        }
        self.emitRoute()
      })
    observers.append(
      center.addObserver(
        forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
      ) { [weak self] _ in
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
      if !input.isVoiceProcessingEnabled {
        try? input.setVoiceProcessingEnabled(true)
      }
      configureVoiceProcessing(input)
      // A new route may bring a new mic format (Bluetooth is 16 kHz): the tap and converter follow it.
      let inFormat = input.outputFormat(forBus: 0)
      if inFormat.sampleRate > 0, inFormat.channelCount > 0,
        tapFormat.map({ $0 != inFormat }) ?? true,
        let converter = AVAudioConverter(from: inFormat, to: micFormat)
      {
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
    applyRoute(force: false)
    return true
  }

  /// 24 kHz mono PCM16 little-endian to a float buffer in the playback format.
  private func floatBuffer(_ data: Data) -> AVAudioPCMBuffer? {
    let n = data.count / 2
    guard n > 0,
      let buffer = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(n)),
      let dst = buffer.floatChannelData?[0]
    else { return nil }
    buffer.frameLength = AVAudioFrameCount(n)
    data.withUnsafeBytes { raw in
      for i in 0..<n {
        dst[i] =
          Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)))
          / 32768
      }
    }
    return buffer
  }

  private func applyRoute(force: Bool) {
    let session = AVAudioSession.sharedInstance()
    if speaker && !force {
      // A headset or Bluetooth device in use wins over the default loudspeaker.
      let external: [AVAudioSession.Port] = [
        .headphones, .bluetoothHFP, .bluetoothA2DP, .bluetoothLE, .usbAudio, .carAudio,
      ]
      if session.currentRoute.outputs.contains(where: { external.contains($0.portType) }) {
        return
      }
    }
    let onSpeaker = session.currentRoute.outputs.contains(where: { $0.portType == .builtInSpeaker })
    // Re-applying the same override still posts a route change (and stops the engine).
    if !force && (speaker == onSpeaker) { return }
    try? session.overrideOutputAudioPort(speaker ? .speaker : .none)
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

  /// The customer interrupted: drop everything queued at once.
  private func flush() {
    guard let player = player else { return }
    player.stop()
    if engine?.isRunning == true { player.play() }
  }

  private func emit(_ event: [String: Any]) {
    DispatchQueue.main.async { [weak self] in
      self?.sink?(event)
    }
  }

  private func stop() {
    observers.forEach { NotificationCenter.default.removeObserver($0) }
    observers.removeAll()
    guard let engine = engine else { return }
    engine.inputNode.removeTap(onBus: 0)
    player?.stop()
    engine.stop()
    try? engine.inputNode.setVoiceProcessingEnabled(false)
    self.engine = nil
    player = nil
    converter = nil
    tapFormat = nil
    DispatchQueue.main.async { UIDevice.current.isProximityMonitoringEnabled = false }
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
}
