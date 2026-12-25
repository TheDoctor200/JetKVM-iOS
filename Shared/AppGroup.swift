import Foundation

/// The App Group the app and its widget extension share, so widgets can read
/// the device list, statuses, and screen previews the app writes.
enum AppGroup {
  static let id = "group.com.jetcontrol.app"

  /// Shared defaults, falling back to the app's own when the group isn't
  /// available (an unsigned build, say), so nothing crashes.
  static var defaults: UserDefaults {
    UserDefaults(suiteName: id) ?? .standard
  }

  static var containerURL: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
  }
}
