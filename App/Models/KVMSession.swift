import ActivityKit
import Foundation

/// One live connection to a device, plus the view settings that belong to it.
@Observable
final class KVMSession {
  let device: KVMDevice
  let manager = WebRTCManager()
  let preferences: ViewerPreferences
  var terminalOutput: String = ""

  init(device: KVMDevice) {
    self.device = device
    self.preferences = ViewerPreferences(deviceID: device.id)
  }

  var isConnected: Bool { manager.connectionState == .connected }

  var canSendInput: Bool { isConnected && manager.isHIDReady }

  /// Time since the media connection came up, used to decide when a missing
  /// picture stops being "still starting" and becomes a fault worth naming.
  var secondsSinceConnected: TimeInterval {
    guard let connectedAt = manager.connectedAt else { return 0 }
    return Date().timeIntervalSince(connectedAt)
  }

  func connect() {
    manager.connect(to: device) { [weak self] text in
      DispatchQueue.main.async {
        guard let self else { return }
        self.terminalOutput += text
        // Keep the buffer from growing without bound during a long session.
        if self.terminalOutput.count > 40_000 {
          self.terminalOutput = String(self.terminalOutput.suffix(30_000))
        }
      }
    }
    startLiveActivity()
  }

  func reconnect() {
    manager.retry()
  }

  func disconnect() {
    manager.disconnect()
    endLiveActivity()
  }

  // MARK: - Live Activity

  private var liveActivity: Activity<KVMConnectionAttributes>?

  private func startLiveActivity() {
    guard liveActivity == nil,
          ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    let attributes = KVMConnectionAttributes(deviceName: device.name, deviceId: device.id)
    let state = KVMConnectionAttributes.ContentState(
      isConnected: false,
      latencyMs: 0,
      connectionTypeName: device.connectionType.displayName,
      statusMessage: "Connecting…"
    )
    liveActivity = try? Activity.request(
      attributes: attributes,
      content: .init(state: state, staleDate: nil)
    )
  }

  func updateLiveActivity() {
    guard let liveActivity else { return }
    let state = KVMConnectionAttributes.ContentState(
      isConnected: isConnected,
      latencyMs: manager.latencyMs,
      connectionTypeName: device.connectionType.displayName,
      statusMessage: statusMessage
    )
    Task { await liveActivity.update(.init(state: state, staleDate: nil)) }
  }

  private func endLiveActivity() {
    guard let activity = liveActivity else { return }
    liveActivity = nil
    let state = KVMConnectionAttributes.ContentState(
      isConnected: false,
      latencyMs: 0,
      connectionTypeName: device.connectionType.displayName,
      statusMessage: "Session ended"
    )
    Task {
      await activity.end(.init(state: state, staleDate: nil), dismissalPolicy: .after(.now + 5))
    }
  }

  var statusMessage: String {
    switch manager.connectionState {
    case .idle: return "Idle"
    case .authenticating: return "Authenticating"
    case .connecting: return "Connecting"
    case .connected: return "Connected"
    case .disconnected: return "Disconnected"
    case .failed: return "Connection failed"
    }
  }
}
