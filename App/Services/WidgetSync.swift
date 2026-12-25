import ActivityKit
import Foundation
import WidgetKit

/// Keeps the home screen and Lock Screen widgets in step with the app: the
/// device list, each device's last known status, recent sessions, and the last
/// picture of each screen. Widgets can't reach the JetKVMs themselves, so this
/// is everything they know.
///
/// Everything here goes through thread-safe UserDefaults, files, and
/// WidgetCenter, so it can be called from any context.
enum WidgetSync {
  /// Updates device names, symbols, and order. Statuses are applied with
  /// `checkedAt` as their time when a reachability check has just finished;
  /// otherwise only devices that have never been checked take them.
  static func syncDevices(_ devices: [KVMDevice], statuses: [String: DeviceReachability], checkedAt: Date?) {
    let keptIDs = Set(devices.map(\.id))
    var removedIDs: [String] = []
    let changed = WidgetSnapshotStore.update { snapshot in
      let previous = Dictionary(snapshot.devices.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      removedIDs = previous.keys.filter { !keptIDs.contains($0) }
      snapshot.devices = devices.map { device in
        var entry = previous[device.id] ?? WidgetDevice(
          id: device.id,
          name: device.name,
          symbol: device.effectiveSymbol,
          connectionName: device.connectionType.displayName,
          connectionSymbol: device.connectionType.systemImage
        )
        entry.name = device.name
        entry.symbol = device.effectiveSymbol
        entry.connectionName = device.connectionType.displayName
        entry.connectionSymbol = device.connectionType.systemImage
        if let reachability = statuses[device.id], let status = WidgetDeviceStatus(reachability) {
          if let checkedAt {
            entry.status = status
            entry.checkedAt = checkedAt
          } else if entry.status == .unknown {
            entry.status = status
          }
        }
        return entry
      }
      if let active = snapshot.activeDeviceID, !keptIDs.contains(active) {
        snapshot.activeDeviceID = nil
      }
    }
    removedIDs.forEach(WidgetSnapshotStore.removePreview(for:))
    if changed { reload() }
  }

  static func sessionStarted(deviceID: String) {
    let changed = WidgetSnapshotStore.update { snapshot in
      snapshot.activeDeviceID = deviceID
      modify(&snapshot, deviceID) { $0.lastSessionAt = .now }
    }
    if changed { reload() }
  }

  /// A live picture is proof the device is online.
  static func sessionConnected(deviceID: String) {
    let changed = WidgetSnapshotStore.update { snapshot in
      modify(&snapshot, deviceID) { device in
        device.status = .online
        device.checkedAt = .now
      }
    }
    if changed { reload() }
  }

  static func sessionEnded(deviceID: String, resolution: String?, latencyMs: Int, duration: TimeInterval?) {
    let changed = WidgetSnapshotStore.update { snapshot in
      if snapshot.activeDeviceID == deviceID { snapshot.activeDeviceID = nil }
      modify(&snapshot, deviceID) { device in
        device.lastSessionAt = .now
        if let duration { device.lastSessionDuration = duration }
        if let resolution { device.lastResolution = resolution }
        if latencyMs > 0 { device.lastLatencyMs = latencyMs }
      }
    }
    if changed { reload() }
  }

  /// Saves a JPEG of the device's screen for the widgets. Runs off the main
  /// thread; the frame comes from the snapshot store, which is thread-safe.
  static func savePreview(from snapshots: FrameSnapshotStore, deviceID: String) {
    Task.detached(priority: .utility) {
      guard let jpeg = snapshots.makeThumbnailJPEG(),
            WidgetSnapshotStore.writePreview(jpeg, for: deviceID) else { return }
      WidgetSnapshotStore.update { snapshot in
        modify(&snapshot, deviceID) { $0.hasScreenPreview = true }
      }
      // The picture changed even when the flag didn't.
      reload()
      await MainActor.run { ScreenSnapshotCache.snapshotsDidChange() }
    }
  }

  /// Forgets every saved screen picture, for when previews are turned off.
  static func removeAllPreviews() {
    let snapshot = WidgetSnapshotStore.load()
    snapshot.devices.forEach { WidgetSnapshotStore.removePreview(for: $0.id) }
    WidgetSnapshotStore.update { snapshot in
      for index in snapshot.devices.indices { snapshot.devices[index].hasScreenPreview = false }
    }
    reload()
    Task { @MainActor in ScreenSnapshotCache.snapshotsDidChange() }
  }

  /// At launch no session is open yet, so anything left from a previous run
  /// (the app was closed mid-session, say) is cleared away.
  static func appLaunched() {
    if WidgetSnapshotStore.update({ $0.activeDeviceID = nil }) { reload() }
    Task {
      for activity in Activity<KVMConnectionAttributes>.activities {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    }
  }

  private static func modify(_ snapshot: inout WidgetSnapshot, _ deviceID: String, _ change: (inout WidgetDevice) -> Void) {
    guard let index = snapshot.devices.firstIndex(where: { $0.id == deviceID }) else { return }
    change(&snapshot.devices[index])
  }

  private static func reload() {
    WidgetCenter.shared.reloadAllTimelines()
  }
}

extension WidgetDeviceStatus {
  /// Nil while a check is still running, so the last real answer stays.
  init?(_ reachability: DeviceReachability) {
    switch reachability {
    case .online: self = .online
    case .offline: self = .offline
    case .needsSetup, .needsPassword, .needsSignIn: self = .attention
    case .unknown: self = .unknown
    case .checking: return nil
    }
  }
}
