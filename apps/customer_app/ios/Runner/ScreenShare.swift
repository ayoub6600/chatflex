import Flutter
import ReplayKit
import UIKit

/// The app side of «شارك الشاشة»: shows Apple's broadcast sheet for our
/// extension, and hands each picture of the screen to Dart.
final class ScreenShare: NSObject, FlutterStreamHandler {
  static let shared = ScreenShare()
  static let extensionId = "com.chatflex.chatflexCustomer.ScreenBroadcast"

  private var sink: FlutterEventSink?
  private var picker: RPSystemBroadcastPickerView?

  func attach(to registrar: FlutterPluginRegistrar) {
    let methods = FlutterMethodChannel(
      name: "chatflex/screen_share", binaryMessenger: registrar.messenger())
    let events = FlutterEventChannel(
      name: "chatflex/screen_share/events", binaryMessenger: registrar.messenger())
    events.setStreamHandler(self)
    methods.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "pick":
        self?.pick()
        result(nil)
      case "sharing":
        result(ScreenFrames.sharing)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let center = CFNotificationCenterGetDarwinNotifyCenter()
    let me = Unmanaged.passUnretained(self).toOpaque()
    CFNotificationCenterAddObserver(
      center, me,
      { _, observer, _, _, _ in
        guard let observer = observer else { return }
        Unmanaged<ScreenShare>.fromOpaque(observer).takeUnretainedValue().frameReady()
      }, ScreenFrames.frameNote as CFString, nil, .deliverImmediately)
    CFNotificationCenterAddObserver(
      center, me,
      { _, observer, _, _, _ in
        guard let observer = observer else { return }
        Unmanaged<ScreenShare>.fromOpaque(observer).takeUnretainedValue().stateChanged()
      }, ScreenFrames.stateNote as CFString, nil, .deliverImmediately)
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

  /// Apple only lets its own button start a screen broadcast: an invisible
  /// one is tapped for the person, and Apple's sheet asks them to confirm.
  private func pick() {
    DispatchQueue.main.async {
      let picker =
        self.picker ?? RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
      picker.preferredExtension = ScreenShare.extensionId
      picker.showsMicrophoneButton = false
      self.picker = picker
      if let button = picker.subviews.compactMap({ $0 as? UIButton }).first {
        button.sendActions(for: .touchUpInside)
      }
    }
  }

  private func frameReady() {
    guard let (jpeg, changed) = ScreenFrames.read() else { return }
    DispatchQueue.main.async { [weak self] in
      self?.sink?(["type": "frame", "jpeg": FlutterStandardTypedData(bytes: jpeg), "changed": changed])
    }
  }

  private func stateChanged() {
    let on = ScreenFrames.sharing
    DispatchQueue.main.async { [weak self] in
      self?.sink?(["type": "state", "sharing": on])
    }
  }
}
