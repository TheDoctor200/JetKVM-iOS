import Foundation

// Values exchanged with the device over JSON-RPC. Kept free of WebRTC and UI
// imports so the parsing can be exercised on its own.

enum RPCError: LocalizedError, Equatable {
  case notConnected
  case timeout
  case encodingFailed
  case remote(String)

  var errorDescription: String? {
    switch self {
    case .notConnected: return "Not connected to the device."
    case .timeout: return "The device did not respond in time."
    case .encodingFailed: return "The request could not be encoded."
    case .remote(let message): return message
    }
  }
}

/// Result of `GET /device/status` on a JetKVM device.
struct DeviceStatus: Decodable {
  var isSetup: Bool
}

struct DeviceVersion {
  var appVersion: String
  var systemVersion: String
}

/// State of the HDMI input, pushed by the `videoInputState` notification and
/// readable via `getVideoState`.
struct VideoInputState: Equatable {
  var ready: Bool
  var error: String?
  var width: Int
  var height: Int
  var fps: Double

  init(ready: Bool = false, error: String? = nil, width: Int = 0, height: Int = 0, fps: Double = 0) {
    self.ready = ready
    self.error = error
    self.width = width
    self.height = height
    self.fps = fps
  }

  init(from dictionary: [String: Any]) {
    ready = dictionary["ready"] as? Bool ?? false
    let reportedError = dictionary["error"] as? String
    error = (reportedError?.isEmpty ?? true) ? nil : reportedError
    width = dictionary["width"] as? Int ?? 0
    height = dictionary["height"] as? Int ?? 0
    fps = (dictionary["fps"] as? Double) ?? Double(dictionary["fps"] as? Int ?? 0)
  }

  var hasSignal: Bool { ready && width > 0 && height > 0 }

  var resolutionLabel: String {
    guard width > 0, height > 0 else { return "No signal" }
    return fps > 0 ? "\(width)×\(height) · \(Int(fps.rounded())) fps" : "\(width)×\(height)"
  }

  /// Human-readable reason the input is unusable, if any.
  var errorMessage: String? {
    switch error {
    case "no_signal": return "No HDMI signal"
    case "no_lock": return "Cannot lock to the HDMI signal"
    case "out_of_range": return "HDMI mode out of range"
    case .some(let other): return other
    case .none: return nil
    }
  }
}

struct ATXState {
  var power: Bool
  var hdd: Bool
}

enum ATXAction: String, Identifiable {
  case powerShort = "power-short"
  case powerLong = "power-long"
  case reset = "reset"

  var id: String { rawValue }
}

struct DCPowerState {
  var isOn: Bool
  var voltage: Double
  var current: Double
  var power: Double
}

struct WakeOnLanDevice: Identifiable, Codable, Hashable {
  var id: String { macAddress }
  var name: String
  var macAddress: String
}

struct BacklightSettings: Equatable {
  var maxBrightness: Int
  var dimAfter: Int
  var offAfter: Int
}

struct VirtualMediaState {
  let source: String
  let mode: String
  let location: String
  let size: Int64
}

struct SerialSettings: Equatable {
  var baudRate: String
  var dataBits: String
  var stopBits: String
  var parity: String
}

struct NetworkState {
  let interfaceName: String
  let hostname: String
  let macAddress: String
  let online: Bool
  let ipv4Address: String
}

struct NetworkSettings {
  var hostname: String
  var ipv4Mode: String
  var address: String
  var netmask: String
  var gateway: String
  var dns: [String]
  /// The untouched settings object from `getNetworkSettings`, used so that saving
  /// preserves keys this app does not expose.
  var raw: [String: Any] = [:]

  var rpcValue: [String: Any] {
    var value = raw
    value["hostname"] = hostname
    value["ipv4_mode"] = ipv4Mode
    var staticConfig = (raw["ipv4_static"] as? [String: Any]) ?? [:]
    staticConfig["address"] = address
    staticConfig["netmask"] = netmask
    staticConfig["gateway"] = gateway
    staticConfig["dns"] = dns
    value["ipv4_static"] = staticConfig
    return value
  }
}

struct TLSState {
  var mode: String
  var certificate: String?

  var isEnabled: Bool { mode != "disabled" && !mode.isEmpty }
}
