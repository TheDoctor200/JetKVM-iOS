import Foundation
import ActivityKit

@Observable
class KVMSession {
  var device: KVMDevice
  var manager: WebRTCManager
  var terminalOutput: String = ""

  init(device: KVMDevice) {
    self.device = device
    self.manager = WebRTCManager()
  }

  var isConnected: Bool {
    if case .connected = manager.connectionState { return true }
    return false
  }

  func connect() {
    manager.connect(to: device) { [weak self] text in
      DispatchQueue.main.async {
        self?.terminalOutput += text
      }
    }
    if #available(iOS 16.2, *) {
      startLiveActivity()
    }
  }

  func disconnect() {
    manager.disconnect()
    if #available(iOS 16.2, *) {
      endLiveActivity()
    }
  }

  // MARK: - Live Activity

  private var liveActivity: Activity<KVMConnectionAttributes>?

  @available(iOS 16.2, *)
  private func startLiveActivity() {
    let attributes = KVMConnectionAttributes(
      deviceName: device.name,
      deviceId: device.id
    )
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

  @available(iOS 16.2, *)
  func updateLiveActivity() {
    let state = KVMConnectionAttributes.ContentState(
      isConnected: isConnected,
      latencyMs: manager.latencyMs,
      connectionTypeName: device.connectionType.displayName,
      statusMessage: isConnected ? "Connected" : "Disconnected"
    )
    Task {
      await liveActivity?.update(.init(state: state, staleDate: nil))
    }
  }

  @available(iOS 16.2, *)
  private func endLiveActivity() {
    let state = KVMConnectionAttributes.ContentState(
      isConnected: false,
      latencyMs: 0,
      connectionTypeName: device.connectionType.displayName,
      statusMessage: "Session ended"
    )
    Task {
      await liveActivity?.end(.init(state: state, staleDate: nil), dismissalPolicy: .after(.now + 5))
    }
  }
}
