import Foundation
import SwiftUI

/// Whether a saved device can be reached right now.
enum DeviceReachability: Equatable {
  case unknown
  case checking
  case online
  case offline
  case needsSetup
  case needsPassword
  case needsSignIn

  var label: String {
    switch self {
    case .unknown: return "Not checked"
    case .checking: return "Checking…"
    case .online: return "Online"
    case .offline: return "Offline"
    case .needsSetup: return "Needs setup"
    case .needsPassword: return "Password needed"
    case .needsSignIn: return "Sign-in needed"
    }
  }

  var color: Color {
    switch self {
    case .online: return Color("StatusOnline")
    case .offline: return Color("StatusOffline")
    case .needsSetup, .needsPassword, .needsSignIn: return .orange
    case .unknown, .checking: return Color("StatusOffline").opacity(0.5)
    }
  }

  var isBlocking: Bool {
    self == .needsSetup || self == .needsPassword || self == .needsSignIn
  }
}

/// Keeps a light-touch online/offline picture of every saved device.
///
/// Local devices are probed with the same `/device/status` endpoint used for
/// discovery; cloud devices come from the cloud's own device list, which already
/// knows whether the device holds a signaling connection.
@Observable
@MainActor
final class ReachabilityMonitor {
  private(set) var statuses: [String: DeviceReachability] = [:]
  private(set) var isRefreshing = false

  private var refreshTask: Task<Void, Never>?

  func status(for device: KVMDevice) -> DeviceReachability {
    statuses[device.id] ?? .unknown
  }

  func refresh(devices: [KVMDevice]) {
    refreshTask?.cancel()
    guard !devices.isEmpty else { return }

    refreshTask = Task { [weak self] in
      guard let self else { return }
      self.isRefreshing = true
      defer { self.isRefreshing = false }

      for device in devices where self.statuses[device.id] == nil {
        self.statuses[device.id] = .checking
      }

      await withTaskGroup(of: (String, DeviceReachability).self) { group in
        let cloudDevices = devices.filter(\.isCloud)
        let directDevices = devices.filter { !$0.isCloud }

        for device in directDevices {
          group.addTask { (device.id, await Self.probeDirect(device)) }
        }
        if !cloudDevices.isEmpty {
          group.addTask { ("", .unknown) }
        }

        for await (id, status) in group where !id.isEmpty {
          if Task.isCancelled { return }
          self.statuses[id] = status
        }
      }

      await self.refreshCloud(devices: devices.filter(\.isCloud))
    }
  }

  private static func probeDirect(_ device: KVMDevice) async -> DeviceReachability {
    let api = DeviceAPI(device: device)
    do {
      let status = try await api.status()
      guard status.isSetup else { return .needsSetup }
      if await api.isAuthorized() { return .online }
      // A password-mode device rejects the probe until we log in.
      guard let password = DeviceCredentials.password(for: device.id), !password.isEmpty else {
        return .needsPassword
      }
      do {
        try await api.login(password: password)
        return .online
      } catch {
        return .needsPassword
      }
    } catch {
      return .offline
    }
  }

  /// Cloud devices are grouped by backend so each cloud is asked only once.
  private func refreshCloud(devices: [KVMDevice]) async {
    guard !devices.isEmpty else { return }
    let grouped = Dictionary(grouping: devices) { $0.cloudProvider.apiURL }

    for (_, group) in grouped {
      guard let provider = group.first?.cloudProvider else { continue }
      let api = CloudAPI(provider: provider)
      let listed: [CloudDevice]
      do {
        listed = try await api.devices()
      } catch CloudAPIError.notSignedIn {
        // Cloud devices are reached through an account, not a device password.
        for device in group { statuses[device.id] = .needsSignIn }
        continue
      } catch {
        for device in group { statuses[device.id] = .unknown }
        continue
      }
      let online = Set(listed.filter(\.online).map(\.id))
      for device in group {
        guard let cloudID = device.cloudDeviceId else { continue }
        statuses[device.id] = online.contains(cloudID) ? .online : .offline
      }
    }
  }
}
