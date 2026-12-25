import Foundation

/// What the app knows about its devices, written for the widgets to read.
///
/// Widgets can't reach the JetKVMs themselves, so they show the app's last
/// look at each one, with the time it was taken.
struct WidgetSnapshot: Codable, Equatable {
  var devices: [WidgetDevice] = []
  /// The device with a session open right now, if any.
  var activeDeviceID: String?
  var updatedAt: Date = .distantPast

  func device(id: String?) -> WidgetDevice? {
    guard let id else { return nil }
    return devices.first { $0.id == id }
  }

  /// The device used most recently, falling back to the first one.
  var mostRecentDevice: WidgetDevice? {
    if let active = device(id: activeDeviceID) { return active }
    let used = devices.filter { $0.lastSessionAt != nil }
    return used.max { ($0.lastSessionAt ?? .distantPast) < ($1.lastSessionAt ?? .distantPast) } ?? devices.first
  }

  var onlineCount: Int { devices.filter { $0.status == .online }.count }

  static let placeholder = WidgetSnapshot(
    devices: [
      WidgetDevice(id: "preview-1", name: "Workstation", symbol: "desktopcomputer", connectionName: "Local",
                   connectionSymbol: "wifi", status: .online, checkedAt: .now,
                   lastSessionAt: .now.addingTimeInterval(-3_600), lastResolution: "1920×1080", lastLatencyMs: 9),
      WidgetDevice(id: "preview-2", name: "Home Server", symbol: "server.rack", connectionName: "Tailscale",
                   connectionSymbol: "network.badge.shield.half.filled", status: .online, checkedAt: .now,
                   lastSessionAt: .now.addingTimeInterval(-86_400), lastResolution: "2560×1440", lastLatencyMs: 24),
      WidgetDevice(id: "preview-3", name: "Media PC", symbol: "appletv.fill", connectionName: "Cloud",
                   connectionSymbol: "cloud", status: .offline, checkedAt: .now)
    ],
    updatedAt: .now
  )
}

/// One device as a widget shows it.
struct WidgetDevice: Codable, Equatable, Identifiable {
  var id: String
  var name: String
  var symbol: String
  var connectionName: String
  var connectionSymbol: String
  var status: WidgetDeviceStatus = .unknown
  /// When `status` was last confirmed.
  var checkedAt: Date?
  var lastSessionAt: Date?
  var lastSessionDuration: TimeInterval?
  var lastResolution: String?
  var lastLatencyMs: Int?
  var hasScreenPreview = false
}

enum WidgetDeviceStatus: String, Codable, Equatable {
  case online
  case offline
  /// Reachable but needs something first: setup, a password, or a sign-in.
  case attention
  case unknown

  var label: String {
    switch self {
    case .online: return "Online"
    case .offline: return "Offline"
    case .attention: return "Needs attention"
    case .unknown: return "Not checked"
    }
  }

  var systemImage: String {
    switch self {
    case .online: return "checkmark.circle.fill"
    case .offline: return "xmark.circle.fill"
    case .attention: return "exclamationmark.circle.fill"
    case .unknown: return "questionmark.circle"
    }
  }
}

/// Reads and writes the snapshot and screen previews in the App Group.
enum WidgetSnapshotStore {
  private static let key = "jetkvm_widget_snapshot_v1"

  static func load() -> WidgetSnapshot {
    guard let data = AppGroup.defaults.data(forKey: key),
          let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
      return WidgetSnapshot()
    }
    return snapshot
  }

  /// Applies `change` and saves. Returns whether anything actually changed, so
  /// callers only reload widgets when there's something new to show.
  @discardableResult
  static func update(_ change: (inout WidgetSnapshot) -> Void) -> Bool {
    let old = load()
    var new = old
    change(&new)
    guard new != old else { return false }
    new.updatedAt = .now
    guard let data = try? JSONEncoder().encode(new) else { return false }
    AppGroup.defaults.set(data, forKey: key)
    return true
  }

  // MARK: Screen previews

  private static var previewsFolder: URL? {
    AppGroup.containerURL?.appending(path: "ScreenPreviews", directoryHint: .isDirectory)
  }

  static func previewURL(for deviceID: String) -> URL? {
    // Device IDs are UUIDs, but keep the file name safe whatever they are.
    let safe = deviceID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? deviceID
    return previewsFolder?.appending(path: "\(safe).jpg")
  }

  static func writePreview(_ jpeg: Data, for deviceID: String) -> Bool {
    guard let folder = previewsFolder, let url = previewURL(for: deviceID) else { return false }
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try jpeg.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      return true
    } catch {
      return false
    }
  }

  static func removePreview(for deviceID: String) {
    guard let url = previewURL(for: deviceID) else { return }
    try? FileManager.default.removeItem(at: url)
  }

  static func previewData(for deviceID: String) -> Data? {
    guard let url = previewURL(for: deviceID) else { return nil }
    return try? Data(contentsOf: url)
  }
}
