import Foundation
import WebRTC

/// JSON-RPC 2.0 client for the `rpc` data channel.
///
/// Method names and parameter shapes mirror the firmware's `rpcHandlers` table.
/// Parameters are matched by name, and handlers that take a struct expect it
/// nested under a single named parameter (usually `params` or `settings`).
final class JSONRPCService: @unchecked Sendable {
  private let lock = NSLock()
  private var dataChannel: RTCDataChannel?
  private var pendingRequests: [Int: CheckedContinuation<Any?, Error>] = [:]
  private var requestCounter = 0
  private var onNotification: ((String, Any?) -> Void)?

  /// How long a call waits before giving up on the device.
  var timeout: Duration = .seconds(10)

  var isReady: Bool {
    withLock { dataChannel?.readyState == .open }
  }

  func setChannel(_ channel: RTCDataChannel, onNotification: @escaping (String, Any?) -> Void) {
    withLock {
      self.dataChannel = channel
      self.onNotification = onNotification
    }
  }

  /// Fails every in-flight call. Called when the peer connection goes away so that
  /// awaiting callers do not hang until their individual timeouts fire.
  func reset() {
    let pending: [Int: CheckedContinuation<Any?, Error>] = withLock {
      let current = pendingRequests
      pendingRequests.removeAll()
      dataChannel = nil
      return current
    }
    for (_, continuation) in pending {
      continuation.resume(throwing: RPCError.notConnected)
    }
  }

  func receive(data: Data) {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

    if let id = json["id"] as? Int {
      let continuation = takeRequest(id)
      if let error = json["error"] as? [String: Any] {
        let message = (error["message"] as? String)
          ?? (error["data"] as? String)
          ?? "The device reported an error."
        continuation?.resume(throwing: RPCError.remote(message))
      } else {
        continuation?.resume(returning: json["result"])
      }
    } else if let method = json["method"] as? String {
      withLock { onNotification }?(method, json["params"])
    }
  }

  /// Runs `body` while holding the lock. Kept synchronous so async callers never
  /// touch the lock directly.
  private func withLock<T>(_ body: () -> T) -> T {
    lock.lock()
    defer { lock.unlock() }
    return body()
  }

  private func takeRequest(_ id: Int) -> CheckedContinuation<Any?, Error>? {
    withLock { pendingRequests.removeValue(forKey: id) }
  }

  /// Reserves an id for the next call, or nil when the channel is not usable.
  private func reserveRequest() -> (channel: RTCDataChannel, id: Int)? {
    withLock {
      guard let channel = dataChannel, channel.readyState == .open else { return nil }
      requestCounter += 1
      return (channel, requestCounter)
    }
  }

  @discardableResult
  func call(_ method: String, params: [String: Any] = [:]) async throws -> Any? {
    guard let reserved = reserveRequest() else { throw RPCError.notConnected }
    let channel = reserved.channel
    let id = reserved.id

    let payload: [String: Any] = [
      "jsonrpc": "2.0",
      "method": method,
      "params": params,
      "id": id
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: payload) else {
      throw RPCError.encodingFailed
    }

    let timeoutDuration = timeout
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        withLock { pendingRequests[id] = continuation }
        channel.sendData(RTCDataBuffer(data: data, isBinary: false))

        Task { [weak self] in
          try? await Task.sleep(for: timeoutDuration)
          self?.takeRequest(id)?.resume(throwing: RPCError.timeout)
        }
      }
    } onCancel: { [weak self] in
      self?.takeRequest(id)?.resume(throwing: CancellationError())
    }
  }

  // MARK: - Session

  func ping() async throws {
    try await call("ping")
  }

  func reboot(force: Bool = false) async throws {
    try await call("reboot", params: ["force": force])
  }

  func getDeviceID() async throws -> String {
    (try await call("getDeviceID")) as? String ?? ""
  }

  func getLocalVersion() async throws -> DeviceVersion {
    let result = try await call("getLocalVersion") as? [String: Any] ?? [:]
    return DeviceVersion(
      appVersion: result["appVersion"] as? String ?? "",
      systemVersion: result["systemVersion"] as? String ?? ""
    )
  }

  // MARK: - Input

  /// Scroll wheel. The firmware has no wheel handler on the binary HID channel,
  /// so this is the only path that actually moves the wheel.
  func wheelReport(wheelY: Int) async throws {
    try await call("wheelReport", params: ["wheelY": wheelY])
  }

  func getKeyboardLayout() async throws -> String {
    (try await call("getKeyboardLayout")) as? String ?? "en-US"
  }

  // MARK: - Video

  func getVideoState() async throws -> VideoInputState {
    let result = try await call("getVideoState") as? [String: Any] ?? [:]
    return VideoInputState(from: result)
  }

  func getStreamQualityFactor() async throws -> Double {
    let result = try await call("getStreamQualityFactor")
    return (result as? Double) ?? Double(result as? Int ?? 1)
  }

  func setStreamQualityFactor(_ factor: Double) async throws {
    try await call("setStreamQualityFactor", params: ["factor": factor])
  }

  func getEDID() async throws -> String {
    (try await call("getEDID")) as? String ?? ""
  }

  func setEDID(_ edid: String) async throws {
    try await call("setEDID", params: ["edid": edid])
  }

  // MARK: - On-device display

  /// Rotation of the JetKVM's own front LCD, not the captured HDMI image.
  /// The firmware stores it as a string.
  func getDisplayRotation() async throws -> String {
    let result = try await call("getDisplayRotation") as? [String: Any]
    if let rotation = result?["rotation"] as? String { return rotation }
    if let rotation = result?["rotation"] as? Int { return String(rotation) }
    return "270"
  }

  func setDisplayRotation(_ rotation: String) async throws {
    try await call("setDisplayRotation", params: ["params": ["rotation": rotation]])
  }

  func getBacklightSettings() async throws -> BacklightSettings {
    let result = try await call("getBacklightSettings") as? [String: Any] ?? [:]
    return BacklightSettings(
      maxBrightness: result["max_brightness"] as? Int ?? 64,
      dimAfter: result["dim_after"] as? Int ?? 120,
      offAfter: result["off_after"] as? Int ?? 1800
    )
  }

  func setBacklightSettings(_ settings: BacklightSettings) async throws {
    try await call("setBacklightSettings", params: ["params": [
      "max_brightness": settings.maxBrightness,
      "dim_after": settings.dimAfter,
      "off_after": settings.offAfter
    ]])
  }

  // MARK: - Power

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

  func getDCPowerState() async throws -> DCPowerState {
    let result = try await call("getDCPowerState") as? [String: Any] ?? [:]
    return DCPowerState(
      isOn: result["isOn"] as? Bool ?? false,
      voltage: result["voltage"] as? Double ?? 0,
      current: result["current"] as? Double ?? 0,
      power: result["power"] as? Double ?? 0
    )
  }

  func setDCPowerState(_ enabled: Bool) async throws {
    try await call("setDCPowerState", params: ["enabled": enabled])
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
    try await call("setWakeOnLanDevices", params: ["params": ["devices": mapped]])
  }

  func wakeOnLan(macAddress: String) async throws {
    try await call("sendWOLMagicPacket", params: ["macAddress": macAddress])
  }

  // MARK: - USB

  /// The kernel's USB device state: "configured" once the computer has set up
  /// the JetKVM's keyboard and mouse.
  func getUSBState() async throws -> String {
    (try await call("getUSBState")) as? String ?? "unknown"
  }

  func getUSBEmulationState() async throws -> Bool {
    (try await call("getUsbEmulationState")) as? Bool ?? false
  }

  func setUSBEmulationState(_ enabled: Bool) async throws {
    try await call("setUsbEmulationState", params: ["enabled": enabled])
  }

  func getJigglerState() async throws -> Bool {
    (try await call("getJigglerState")) as? Bool ?? false
  }

  func setJigglerState(_ enabled: Bool) async throws {
    try await call("setJigglerState", params: ["enabled": enabled])
  }

  // MARK: - Virtual media

  func getMassStorageMode() async throws -> String {
    (try await call("getMassStorageMode")) as? String ?? "cdrom"
  }

  /// Accepts only `cdrom` or `file`.
  func setMassStorageMode(_ mode: String) async throws {
    try await call("setMassStorageMode", params: ["mode": mode])
  }

  func getVirtualMediaState() async throws -> VirtualMediaState? {
    guard let result = try await call("getVirtualMediaState") as? [String: Any] else { return nil }
    return VirtualMediaState(
      source: result["source"] as? String ?? "",
      mode: result["mode"] as? String ?? "",
      location: (result["url"] as? String) ?? (result["filename"] as? String) ?? "",
      size: (result["size"] as? Int64) ?? Int64(result["size"] as? Int ?? 0)
    )
  }

  /// `mode` must be `CDROM` or `Disk`.
  func mountWithHTTP(url: String, mode: String) async throws {
    try await call("mountWithHTTP", params: ["url": url, "mode": mode])
  }

  func mountWithStorage(filename: String, mode: String) async throws {
    try await call("mountWithStorage", params: ["filename": filename, "mode": mode])
  }

  func unmountImage() async throws {
    try await call("unmountImage")
  }

  func listStorageFiles() async throws -> [String] {
    let result = try await call("listStorageFiles")
    if let files = result as? [String] { return files }
    if let dict = result as? [String: Any], let files = dict["files"] as? [[String: Any]] {
      return files.compactMap { $0["filename"] as? String }
    }
    return (result as? [[String: Any]])?.compactMap { $0["filename"] as? String } ?? []
  }

  func deleteStorageFile(_ filename: String) async throws {
    try await call("deleteStorageFile", params: ["filename": filename])
  }

  // MARK: - Serial

  func getSerialSettings() async throws -> SerialSettings {
    let result = try await call("getSerialSettings") as? [String: Any] ?? [:]
    return SerialSettings(
      baudRate: Self.string(result["baudRate"], default: "115200"),
      dataBits: Self.string(result["dataBits"], default: "8"),
      stopBits: Self.string(result["stopBits"], default: "1"),
      parity: Self.string(result["parity"], default: "none")
    )
  }

  /// Every serial field is a string on the device side.
  func setSerialSettings(_ settings: SerialSettings) async throws {
    try await call("setSerialSettings", params: [
      "settings": [
        "baudRate": settings.baudRate,
        "dataBits": settings.dataBits,
        "stopBits": settings.stopBits,
        "parity": settings.parity
      ]
    ])
  }

  // MARK: - Network

  func getNetworkState() async throws -> NetworkState {
    let result = try await call("getNetworkState") as? [String: Any] ?? [:]
    return NetworkState(
      interfaceName: result["interface_name"] as? String ?? "",
      hostname: result["hostname"] as? String ?? "",
      macAddress: result["mac_address"] as? String ?? "",
      online: result["online"] as? Bool ?? false,
      ipv4Address: result["ipv4_address"] as? String ?? ""
    )
  }

  func getNetworkSettings() async throws -> NetworkSettings {
    let result = try await call("getNetworkSettings") as? [String: Any] ?? [:]
    let staticConfig = result["ipv4_static"] as? [String: Any]
    return NetworkSettings(
      hostname: result["hostname"] as? String ?? "jetkvm",
      ipv4Mode: result["ipv4_mode"] as? String ?? "dhcp",
      address: staticConfig?["address"] as? String ?? "",
      netmask: staticConfig?["netmask"] as? String ?? "",
      gateway: staticConfig?["gateway"] as? String ?? "",
      dns: staticConfig?["dns"] as? [String] ?? [],
      raw: result
    )
  }

  /// Sends back the settings object the device returned, with only the edited
  /// fields replaced, so unrelated keys keep their current values.
  func setNetworkSettings(_ settings: NetworkSettings) async throws {
    try await call("setNetworkSettings", params: ["settings": settings.rpcValue])
  }

  func renewDHCPLease() async throws {
    try await call("renewDHCPLease")
  }

  func getTLSState() async throws -> TLSState {
    let result = try await call("getTLSState") as? [String: Any] ?? [:]
    return TLSState(
      mode: result["mode"] as? String ?? "disabled",
      certificate: result["certificate"] as? String
    )
  }

  func setTLSState(mode: String) async throws {
    try await call("setTLSState", params: ["state": ["mode": mode]])
  }

  // MARK: - Maintenance

  func getDevModeState() async throws -> Bool {
    let result = try await call("getDevModeState") as? [String: Any]
    return result?["enabled"] as? Bool ?? false
  }

  func setDevModeState(_ enabled: Bool) async throws {
    try await call("setDevModeState", params: ["enabled": enabled])
  }

  func getSSHKeyState() async throws -> String {
    (try await call("getSSHKeyState")) as? String ?? ""
  }

  func setSSHKeyState(_ key: String) async throws {
    try await call("setSSHKeyState", params: ["sshKey": key])
  }

  func getAutoUpdateState() async throws -> Bool {
    (try await call("getAutoUpdateState")) as? Bool ?? false
  }

  func setAutoUpdateState(_ enabled: Bool) async throws {
    try await call("setAutoUpdateState", params: ["enabled": enabled])
  }

  func isUpdatePending() async throws -> Bool {
    (try await call("isUpdatePending")) as? Bool ?? false
  }

  func tryUpdate() async throws {
    try await call("tryUpdate")
  }

  private static func string(_ value: Any?, default fallback: String) -> String {
    if let string = value as? String, !string.isEmpty { return string }
    if let int = value as? Int { return String(int) }
    return fallback
  }
}
