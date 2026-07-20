import Foundation
import WebRTC

@Observable
class JSONRPCService {
  private var dataChannel: RTCDataChannel?
  private var pendingRequests: [Int: CheckedContinuation<Any?, Error>] = [:]
  private var requestCounter = 0
  private var onNotification: ((String, Any?) -> Void)?

  var isReady: Bool { dataChannel?.readyState == .open }

  func setChannel(_ channel: RTCDataChannel, onNotification: @escaping (String, Any?) -> Void) {
    self.dataChannel = channel
    self.onNotification = onNotification
  }

  func receive(data: Data) {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

    if let id = json["id"] as? Int {
      let continuation = pendingRequests.removeValue(forKey: id)
      if let error = json["error"] as? [String: Any],
         let message = error["message"] as? String {
        continuation?.resume(throwing: RPCError.remote(message))
      } else {
        continuation?.resume(returning: json["result"])
      }
    } else if let method = json["method"] as? String {
      onNotification?(method, json["params"])
    }
  }

  @discardableResult
  func call(_ method: String, params: [String: Any] = [:]) async throws -> Any? {
    guard let channel = dataChannel, channel.readyState == .open else {
      throw RPCError.notConnected
    }
    requestCounter += 1
    let id = requestCounter
    let payload: [String: Any] = [
      "jsonrpc": "2.0",
      "method": method,
      "params": params,
      "id": id
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: payload),
          let str = String(data: data, encoding: .utf8) else {
      throw RPCError.encodingFailed
    }
    let buffer = RTCDataBuffer(data: Data(str.utf8), isBinary: false)
    channel.sendData(buffer)

    return try await withCheckedThrowingContinuation { continuation in
      pendingRequests[id] = continuation
      Task {
        try? await Task.sleep(nanoseconds: 10_000_000_000)
        if let cont = pendingRequests.removeValue(forKey: id) {
          cont.resume(throwing: RPCError.timeout)
        }
      }
    }
  }

  // MARK: - Device Methods

  func ping() async throws -> String {
    _ = try await call("ping")
    return "pong"
  }

  func reboot(force: Bool = false) async throws {
    try await call("reboot", params: ["force": force])
  }

  func getStreamQualityFactor() async throws -> Double {
    let result = try await call("getStreamQualityFactor")
    return result as? Double ?? 1.0
  }

  func setStreamQualityFactor(_ factor: Double) async throws {
    try await call("setStreamQualityFactor", params: ["factor": factor])
  }

  func getVideoCodecPreference() async throws -> String {
    let result = try await call("getVideoCodecPreference")
    return result as? String ?? "auto"
  }

  func setVideoCodecPreference(_ codec: String) async throws {
    try await call("setVideoCodecPreference", params: ["codec": codec])
  }

  func getATXState() async throws -> ATXState {
    let result = try await call("getATXState") as? [String: Any]
    return ATXState(
      power: result?["power"] as? Bool ?? false,
      hdd: result?["hdd"] as? Bool ?? false
    )
  }

  func setATXPowerAction(_ action: ATXAction) async throws {
    try await call("setATXPowerAction", params: ["action": action.rawValue])
  }

  func getUSBEmulationState() async throws -> Bool {
    let result = try await call("getUsbEmulationState")
    return result as? Bool ?? false
  }

  func setUSBEmulationState(_ enabled: Bool) async throws {
    try await call("setUsbEmulationState", params: ["enabled": enabled])
  }

  func getAudioConfig() async throws -> Bool {
    let result = try await call("getAudioConfig") as? [String: Any]
    return result?["enabled"] as? Bool ?? false
  }

  func setAudioConfig(enabled: Bool) async throws {
    try await call("setAudioConfig", params: ["enabled": enabled])
  }

  func getDevModeState() async throws -> Bool {
    let result = try await call("getDevModeState") as? [String: Any]
    return result?["enabled"] as? Bool ?? false
  }

  func setDevModeState(_ enabled: Bool) async throws {
    try await call("setDevModeState", params: ["enabled": enabled])
  }

  func getSSHKeyState() async throws -> String {
    let result = try await call("getSSHKeyState")
    return result as? String ?? ""
  }

  func setSSHKeyState(_ key: String) async throws {
    try await call("setSSHKeyState", params: ["sshKey": key])
  }

  func getAutoUpdateState() async throws -> Bool {
    let result = try await call("getAutoUpdateState")
    return result as? Bool ?? false
  }

  func setAutoUpdateState(_ enabled: Bool) async throws {
    try await call("setAutoUpdateState", params: ["enabled": enabled])
  }

  func getWakeOnLanDevices() async throws -> [WakeOnLanDevice] {
    let result = try await call("getWakeOnLanDevices") as? [[String: Any]] ?? []
    return result.compactMap { dict in
      guard let name = dict["name"] as? String,
            let mac = dict["macAddress"] as? String else { return nil }
      return WakeOnLanDevice(name: name, macAddress: mac)
    }
  }

  func setWakeOnLanDevices(_ devices: [WakeOnLanDevice]) async throws {
    let mapped = devices.map { ["name": $0.name, "macAddress": $0.macAddress] }
    try await call("setWakeOnLanDevices", params: ["devices": mapped])
  }

  func getDisplayRotation() async throws -> Int {
    let result = try await call("getDisplayRotation") as? [String: Any]
    return result?["rotation"] as? Int ?? 0
  }

  func setDisplayRotation(_ rotation: Int) async throws {
    try await call("setDisplayRotation", params: ["rotation": rotation])
  }

  func getBacklightSettings() async throws -> BacklightSettings {
    let result = try await call("getBacklightSettings") as? [String: Any]
    return BacklightSettings(
      maxBrightness: result?["max_brightness"] as? Int ?? 100,
      dimAfter: result?["dim_after"] as? Int ?? 120,
      offAfter: result?["off_after"] as? Int ?? 600
    )
  }

  func setBacklightSettings(_ settings: BacklightSettings) async throws {
    try await call("setBacklightSettings", params: [
      "max_brightness": settings.maxBrightness,
      "dim_after": settings.dimAfter,
      "off_after": settings.offAfter
    ])
  }

  func getEDID() async throws -> String {
    let result = try await call("getEDID")
    return result as? String ?? ""
  }

  func setEDID(_ edid: String) async throws {
    try await call("setEDID", params: ["edid": edid])
  }

  func getDCPowerState() async throws -> Bool {
    let result = try await call("getDCPowerState") as? [String: Any]
    return result?["enabled"] as? Bool ?? false
  }

  func setDCPowerState(_ enabled: Bool) async throws {
    try await call("setDCPowerState", params: ["enabled": enabled])
  }

  func isUpdatePending() async throws -> Bool {
    let result = try await call("isUpdatePending")
    return result as? Bool ?? false
  }

  func getMassStorageMode() async throws -> String {
    let result = try await call("getMassStorageMode")
    return result as? String ?? "cdrom"
  }

  func setMassStorageMode(_ mode: String) async throws {
    try await call("setMassStorageMode", params: ["mode": mode])
  }

  func getTLSState() async throws -> TLSState {
    let result = try await call("getTLSState") as? [String: Any]
    return TLSState(
      enabled: result?["enabled"] as? Bool ?? false,
      certExpiry: result?["certExpiry"] as? String
    )
  }

  func setTLSState(enabled: Bool) async throws {
    try await call("setTLSState", params: ["enabled": enabled])
  }
}

enum RPCError: LocalizedError {
  case notConnected
  case timeout
  case encodingFailed
  case remote(String)

  var errorDescription: String? {
    switch self {
    case .notConnected: return "Not connected to device"
    case .timeout: return "Request timed out"
    case .encodingFailed: return "Failed to encode request"
    case .remote(let msg): return msg
    }
  }
}

// MARK: - Supporting Types

struct ATXState {
  var power: Bool
  var hdd: Bool
}

enum ATXAction: String {
  case powerShort = "power-short"
  case powerLong = "power-long"
  case reset = "reset"
}

struct WakeOnLanDevice: Identifiable, Codable {
  var id: String = UUID().uuidString
  var name: String
  var macAddress: String
}

struct BacklightSettings {
  var maxBrightness: Int
  var dimAfter: Int
  var offAfter: Int
}

struct TLSState {
  var enabled: Bool
  var certExpiry: String?
}
