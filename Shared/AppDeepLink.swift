import Foundation

/// Links that widgets and the Live Activity use to open the app at a
/// particular place, in the form `jetkvm://session/<device id>`.
enum AppDeepLink: Equatable {
  /// Opens, or returns to, a session with this device.
  case session(deviceID: String)
  /// Opens the device list.
  case home

  static let scheme = "jetkvm"

  var url: URL {
    switch self {
    case .session(let deviceID):
      var components = URLComponents()
      components.scheme = Self.scheme
      components.host = "session"
      components.path = "/" + deviceID
      return components.url ?? URL(string: "\(Self.scheme)://home")!
    case .home:
      return URL(string: "\(Self.scheme)://home")!
    }
  }

  init?(url: URL) {
    guard url.scheme?.lowercased() == Self.scheme else { return nil }
    switch url.host?.lowercased() {
    case "session":
      let deviceID = url.pathComponents.dropFirst().first ?? ""
      guard !deviceID.isEmpty else { return nil }
      self = .session(deviceID: deviceID)
    case "home", nil:
      self = .home
    default:
      return nil
    }
  }
}
