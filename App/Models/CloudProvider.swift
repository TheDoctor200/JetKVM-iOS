import Foundation

/// A JetKVM cloud backend. The firmware lets a device be adopted either by
/// JetKVM's own cloud or by a self-hosted one, so the app offers the same choice.
struct CloudProvider: Codable, Hashable, Identifiable {
  var id: String
  var name: String
  /// Where the REST API and signaling socket live, e.g. `https://api.jetkvm.com`.
  var apiURL: String
  /// Where the web app lives, used as the sign-in return destination.
  var appURL: String

  static let jetkvmID = "jetkvm"

  static let jetkvm = CloudProvider(
    id: jetkvmID,
    name: "JetKVM Cloud",
    apiURL: "https://api.jetkvm.com",
    appURL: "https://app.jetkvm.com"
  )

  var isBuiltIn: Bool { id == CloudProvider.jetkvmID }

  var apiHost: String? { URL(string: apiURL)?.host }

  /// WebSocket signaling endpoint for one device on this backend.
  func signalingURL(deviceID: String) -> URL? {
    guard var components = URLComponents(string: apiURL) else { return nil }
    components.scheme = components.scheme == "http" ? "ws" : "wss"
    components.path = "/webrtc/signaling/client"
    components.queryItems = [URLQueryItem(name: "id", value: deviceID)]
    return components.url
  }

  func endpoint(_ path: String) -> URL? {
    guard let base = URL(string: apiURL) else { return nil }
    return URL(string: path, relativeTo: base)
  }

  /// The sign-in flow posts here; the backend redirects on to Google.
  var googleSignInURL: URL? { endpoint("/oidc/google") }

  /// Where the backend sends the browser once sign-in succeeds.
  var signInReturnURL: String { "\(appURL)/devices" }

  var isValid: Bool {
    guard let api = URL(string: apiURL), api.host != nil,
          let app = URL(string: appURL), app.host != nil else { return false }
    return ["http", "https"].contains(api.scheme ?? "") && ["http", "https"].contains(app.scheme ?? "")
  }
}

/// ICE servers handed out by the cloud, used to reach a device across the internet.
struct ICEServerConfig: Equatable {
  var urls: [String]
  var username: String?
  var credential: String?

  /// Parses the `POST /webrtc/ice_config` body, which returns a single object
  /// whose `urls` may be either a string or an array.
  static func parse(_ json: [String: Any]) -> [ICEServerConfig] {
    guard let servers = json["iceServers"] else { return [] }

    if let single = servers as? [String: Any] {
      return [parseServer(single)].compactMap { $0 }
    }
    if let many = servers as? [[String: Any]] {
      return many.compactMap(parseServer)
    }
    return []
  }

  private static func parseServer(_ json: [String: Any]) -> ICEServerConfig? {
    let urls: [String]
    if let list = json["urls"] as? [String] {
      urls = list
    } else if let single = json["urls"] as? String {
      urls = [single]
    } else {
      return nil
    }

    let filtered = urls.filter { !$0.isEmpty }
    guard !filtered.isEmpty else { return nil }

    return ICEServerConfig(
      urls: filtered,
      username: json["username"] as? String,
      credential: json["credential"] as? String
    )
  }

  /// Fallback used when the cloud cannot issue relay credentials. STUN alone is
  /// enough for many networks but will not cross a symmetric NAT.
  static let publicSTUN = ICEServerConfig(
    urls: ["stun:stun.cloudflare.com:3478", "stun:stun.l.google.com:19302"],
    username: nil,
    credential: nil
  )
}

/// A device as listed by `GET /devices` on a cloud backend.
struct CloudDevice: Identifiable, Hashable {
  var id: String
  var name: String
  var online: Bool
  var lastSeen: Date?
  var version: String?

  static func parseList(_ json: [String: Any]) -> [CloudDevice] {
    guard let devices = json["devices"] as? [[String: Any]] else { return [] }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

    return devices.compactMap { entry in
      guard let id = entry["id"] as? String else { return nil }
      var lastSeen: Date?
      if let raw = entry["lastSeen"] as? String {
        lastSeen = formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
      }
      return CloudDevice(
        id: id,
        name: (entry["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id,
        online: entry["online"] as? Bool ?? false,
        lastSeen: lastSeen,
        version: entry["version"] as? String
      )
    }
  }
}

@Observable
final class CloudProviderStore {
  private(set) var providers: [CloudProvider]
  var selectedID: String {
    didSet { UserDefaults.standard.set(selectedID, forKey: CloudProviderStore.selectionKey) }
  }

  private static let listKey = "jetkvm_cloud_providers"
  private static let selectionKey = "jetkvm_cloud_provider_selection"

  init() {
    let stored = UserDefaults.standard.data(forKey: CloudProviderStore.listKey)
      .flatMap { try? JSONDecoder().decode([CloudProvider].self, from: $0) } ?? []
    let all: [CloudProvider] = [.jetkvm] + stored.filter { !$0.isBuiltIn }
    let saved = UserDefaults.standard.string(forKey: CloudProviderStore.selectionKey)
    providers = all
    selectedID = all.contains(where: { $0.id == saved })
      ? (saved ?? CloudProvider.jetkvmID)
      : CloudProvider.jetkvmID
  }

  var selected: CloudProvider {
    providers.first { $0.id == selectedID } ?? .jetkvm
  }

  func add(_ provider: CloudProvider) {
    if let index = providers.firstIndex(where: { $0.id == provider.id }) {
      providers[index] = provider
    } else {
      providers.append(provider)
    }
    selectedID = provider.id
    persist()
  }

  func remove(_ provider: CloudProvider) {
    guard !provider.isBuiltIn else { return }
    providers.removeAll { $0.id == provider.id }
    if selectedID == provider.id { selectedID = CloudProvider.jetkvmID }
    persist()
  }

  private func persist() {
    let custom = providers.filter { !$0.isBuiltIn }
    UserDefaults.standard.set(try? JSONEncoder().encode(custom), forKey: CloudProviderStore.listKey)
  }
}
