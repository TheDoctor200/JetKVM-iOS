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
  var connectionType: ConnectionType
  var cloudDeviceId: String?

  init(
    id: String = UUID().uuidString,
    name: String,
    host: String,
    port: Int = 80,
    connectionType: ConnectionType = .local,
    cloudDeviceId: String? = nil
  ) {
    self.id = id
    self.name = name
    self.host = host
    self.port = port
    self.connectionType = connectionType
    self.cloudDeviceId = cloudDeviceId
  }

  var signalingURL: URL? {
    switch connectionType {
    case .local, .tailscale:
      return URL(string: "ws://\(host):\(port)/webrtc/signaling/client")
    case .cloud:
      guard let deviceId = cloudDeviceId else { return nil }
      return URL(string: "wss://cloud.jetkvm.com/webrtc/signaling/client?id=\(deviceId)")
    }
  }

  var baseURL: URL? {
    switch connectionType {
    case .local, .tailscale:
      return URL(string: "http://\(host):\(port)")
    case .cloud:
      return URL(string: "https://cloud.jetkvm.com")
    }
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
    devices.append(device)
    save()
  }

  func remove(at offsets: IndexSet) {
    devices.remove(atOffsets: offsets)
    save()
  }

  func remove(_ device: KVMDevice) {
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
