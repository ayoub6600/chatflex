import Foundation

/// The App Group folder the screen-share extension and the app share.
/// Compiled into both targets.
enum ScreenFrames {
  static let group = "group.com.chatflex.chatflexCustomer"
  /// Posted (Darwin notification) when a new picture of the screen is ready.
  static let frameNote = "com.chatflex.screen.frame"
  /// Posted when sharing starts or stops.
  static let stateNote = "com.chatflex.screen.state"

  static var folder: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
      .appendingPathComponent("screen", isDirectory: true)
  }

  static func write(_ jpeg: Data, changed: Bool) {
    guard let folder = folder else { return }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? jpeg.write(to: folder.appendingPathComponent("latest.jpg"), options: .atomic)
    try? Data((changed ? "1" : "0").utf8).write(
      to: folder.appendingPathComponent("changed"), options: .atomic)
    post(frameNote)
  }

  static func read() -> (Data, Bool)? {
    guard let folder = folder,
      let jpeg = try? Data(contentsOf: folder.appendingPathComponent("latest.jpg"))
    else { return nil }
    let flag = try? String(contentsOf: folder.appendingPathComponent("changed"), encoding: .utf8)
    return (jpeg, flag != "0")
  }

  static func setSharing(_ on: Bool) {
    guard let folder = folder else { return }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let flag = folder.appendingPathComponent("on")
    if on {
      try? Data("1".utf8).write(to: flag, options: .atomic)
    } else {
      try? FileManager.default.removeItem(at: flag)
      try? FileManager.default.removeItem(at: folder.appendingPathComponent("latest.jpg"))
    }
    post(stateNote)
  }

  static var sharing: Bool {
    guard let folder = folder else { return false }
    return FileManager.default.fileExists(atPath: folder.appendingPathComponent("on").path)
  }

  private static func post(_ name: String) {
    CFNotificationCenterPostNotification(
      CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil,
      true)
  }
}
