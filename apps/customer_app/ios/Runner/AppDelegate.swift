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
