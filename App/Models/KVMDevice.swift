import Foundation

enum ConnectionType: String, Codable, CaseIterable, Identifiable {
  case local
  case cloud
  case tailscale

  var id: String { rawValue }

  var displayName: String {
    switch self {
    case .local: return "Local"
    case .cloud: return "Cloud"
    case .tailscale: return "Tailscale"
    }
  }

  var systemImage: String {
    switch self {
    case .local: return "wifi"
    case .cloud: return "cloud"
    case .tailscale: return "network.badge.shield.half.filled"
    }
  }
}

struct KVMDevice: Identifiable, Codable, Hashable {
  var id: String
  var name: String
  var host: String
  var port: Int
  var macAddress: String?
  var connectionType: ConnectionType
  var cloudDeviceId: String?
  /// The device serves HTTPS with a self-signed certificate when TLS is enabled in its settings.
  var useTLS: Bool
  /// Cloud backend this device was adopted by. Nil means JetKVM's own cloud.
  var cloudAPIURL: String?
  var cloudAppURL: String?
  /// SF Symbol chosen for this device, overriding the connection-type default.
  var iconSymbol: String?
  /// A photo the user picked instead of a symbol, stored downscaled.
  var iconImageData: Data?

  init(
    id: String = UUID().uuidString,
    name: String,
    host: String,
    port: Int = 80,
    macAddress: String? = nil,
    connectionType: ConnectionType = .local,
    cloudDeviceId: String? = nil,
    useTLS: Bool = false,
    cloudAPIURL: String? = nil,
    cloudAppURL: String? = nil,
    iconSymbol: String? = nil,
    iconImageData: Data? = nil
  ) {
    self.id = id
    self.name = name
    self.host = host
    self.port = port
    self.macAddress = macAddress
    self.connectionType = connectionType
    self.cloudDeviceId = cloudDeviceId
    self.useTLS = useTLS
    self.cloudAPIURL = cloudAPIURL
    self.cloudAppURL = cloudAppURL
    self.iconSymbol = iconSymbol
    self.iconImageData = iconImageData
  }

  // Devices stored before TLS support decode without the flag.
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    name = try container.decode(String.self, forKey: .name)
    host = try container.decode(String.self, forKey: .host)
    port = try container.decode(Int.self, forKey: .port)
    macAddress = try container.decodeIfPresent(String.self, forKey: .macAddress)
    connectionType = try container.decode(ConnectionType.self, forKey: .connectionType)
    cloudDeviceId = try container.decodeIfPresent(String.self, forKey: .cloudDeviceId)
    useTLS = try container.decodeIfPresent(Bool.self, forKey: .useTLS) ?? false
    cloudAPIURL = try container.decodeIfPresent(String.self, forKey: .cloudAPIURL)
    cloudAppURL = try container.decodeIfPresent(String.self, forKey: .cloudAppURL)
    iconSymbol = try container.decodeIfPresent(String.self, forKey: .iconSymbol)
    iconImageData = try container.decodeIfPresent(Data.self, forKey: .iconImageData)
  }

  /// Symbol to draw for this device: the chosen one, or a sensible default for
  /// how it connects.
  var effectiveSymbol: String {
    if let iconSymbol, !iconSymbol.isEmpty { return iconSymbol }
    switch connectionType {
    case .local: return "server.rack"
    case .cloud: return "cloud.fill"
    case .tailscale: return "lock.shield.fill"
    }
  }

  /// The cloud backend this device belongs to, defaulting to JetKVM's own.
  var cloudProvider: CloudProvider {
    guard let apiURL = cloudAPIURL, !apiURL.isEmpty else { return .jetkvm }
    return CloudProvider(
      id: apiURL,
      name: URL(string: apiURL)?.host ?? "Custom cloud",
      apiURL: apiURL,
      appURL: cloudAppURL ?? apiURL
    )
  }

  var isCloud: Bool { connectionType == .cloud }

  /// ID prefix for a device opened with Quick Connect, which is never saved.
  static let quickConnectIDPrefix = "quick-connect"

  /// Opened with Quick Connect rather than saved to the device list.
  var isQuickConnect: Bool { id.hasPrefix(Self.quickConnectIDPrefix) }

  /// A device to connect to once, by address, without saving it.
  static func quickConnect(address: String) -> KVMDevice? {
    var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    if !text.contains("://") { text = "http://" + text }
    guard let components = URLComponents(string: text),
          let host = components.host, !host.isEmpty,
          !host.contains(" ") else { return nil }
    let useTLS = components.scheme?.lowercased() == "https"
    return KVMDevice(
      id: quickConnectIDPrefix,
      name: host,
      host: host,
      port: components.port ?? (useTLS ? 443 : 80),
      connectionType: .local,
      useTLS: useTLS
    )
  }

  /// Address line shown under the device name, or empty when it would only
  /// repeat something already on screen.
  ///
  /// A device added by IP is usually named after that IP, and the connection
  /// type is already shown as a chip beside it, so neither is worth a second
  /// line. Only a non-default port adds anything in that case.
  var subtitle: String {
    guard isCloud else {
      let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
      let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
      guard trimmedName == trimmedHost else { return authority }
      let isDefaultPort = (useTLS && port == 443) || (!useTLS && port == 80)
      return isDefaultPort ? "" : "Port \(port)"
    }
    let host = cloudProvider.apiHost ?? cloudProvider.apiURL
    guard let deviceID = cloudDeviceId else { return host }
    return "\(host) · \(deviceID.prefix(8))"
  }

  /// Host and port formatted for a URL, bracketing bare IPv6 literals.
  var authority: String {
    let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
    let escaped = trimmed.contains(":") && !trimmed.hasPrefix("[") ? "[\(trimmed)]" : trimmed
    let isDefaultPort = (useTLS && port == 443) || (!useTLS && port == 80)
    return isDefaultPort ? escaped : "\(escaped):\(port)"
  }

  /// HTTP(S) base for the device's REST API. Cloud devices have no directly reachable REST API.
  var baseURL: URL? {
    switch connectionType {
    case .local, .tailscale:
      return URL(string: "\(useTLS ? "https" : "http")://\(authority)")
    case .cloud:
      return URL(string: cloudProvider.apiURL)
    }
  }

  /// WebSocket endpoint that carries WebRTC signaling.
  var signalingURL: URL? {
    switch connectionType {
    case .local, .tailscale:
      return URL(string: "\(useTLS ? "wss" : "ws")://\(authority)/webrtc/signaling/client")
    case .cloud:
      guard let deviceId = cloudDeviceId, !deviceId.isEmpty else { return nil }
      return cloudProvider.signalingURL(deviceID: deviceId)
    }
  }
}

// MARK: - Credential storage

/// Local device passwords live in the keychain, never in UserDefaults.
enum DeviceCredentials {
  private static let service = "com.jetcontrol.app.device-password"

  static func password(for deviceID: String) -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: deviceID,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
          let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  static func setPassword(_ password: String?, for deviceID: String) {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: deviceID
    ]
    SecItemDelete(query as CFDictionary)

    guard let password, !password.isEmpty, let data = password.data(using: .utf8) else { return }
    var attributes = query
    attributes[kSecValueData as String] = data
    attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    SecItemAdd(attributes as CFDictionary, nil)
  }
}

@Observable
class DeviceStore {
  var devices: [KVMDevice] = []

  private let storageKey = "jetkvm_devices_v1"

  init() {
    load()
  }

  func add(_ device: KVMDevice) {
    if let index = devices.firstIndex(where: { $0.id == device.id || ($0.host == device.host && $0.port == device.port) }) {
      devices[index] = device
    } else {
      devices.append(device)
    }
    save()
  }

  func remove(at offsets: IndexSet) {
    for index in offsets where devices.indices.contains(index) {
      DeviceCredentials.setPassword(nil, for: devices[index].id)
    }
    devices = devices.enumerated()
      .filter { !offsets.contains($0.offset) }
      .map(\.element)
    save()
  }

  func remove(_ device: KVMDevice) {
    DeviceCredentials.setPassword(nil, for: device.id)
    devices.removeAll { $0.id == device.id }
    save()
  }

  func update(_ device: KVMDevice) {
    guard let index = devices.firstIndex(where: { $0.id == device.id }) else { return }
    devices[index] = device
    save()
  }

  var localDevices: [KVMDevice] { devices.filter { $0.connectionType == .local } }
  var cloudDevices: [KVMDevice] { devices.filter { $0.connectionType == .cloud } }
  var tailscaleDevices: [KVMDevice] { devices.filter { $0.connectionType == .tailscale } }

  private func save() {
    guard let data = try? JSONEncoder().encode(devices) else { return }
    UserDefaults.standard.set(data, forKey: storageKey)
  }

  private func load() {
    guard let data = UserDefaults.standard.data(forKey: storageKey),
          let decoded = try? JSONDecoder().decode([KVMDevice].self, from: data) else { return }
    devices = decoded
  }
}

