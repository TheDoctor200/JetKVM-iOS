import Foundation
import Network

/// Classification of the current network path for tuning stream quality and data use.
enum NetworkLinkCondition: String, Equatable, Codable {
  case wifi
  case cellular
  case lowData
  case offline
  case unknown

  var title: String {
    switch self {
    case .wifi: return "Wi-Fi"
    case .cellular: return "Mobile Data"
    case .lowData: return "Low Data Mode"
    case .offline: return "Offline"
    case .unknown: return "Network"
    }
  }

  var shortLabel: String {
    switch self {
    case .wifi: return "Wi-Fi"
    case .cellular: return "Mobile"
    case .lowData: return "Low Data"
    case .offline: return "Offline"
    case .unknown: return "Auto"
    }
  }

  var systemImage: String {
    switch self {
    case .wifi: return "wifi"
    case .cellular: return "cellularbars"
    case .lowData: return "leaf.fill"
    case .offline: return "wifi.slash"
    case .unknown: return "network"
    }
  }

  var isDataConstrained: Bool {
    self == .cellular || self == .lowData
  }
}

/// Observes `NWPathMonitor` to detect whether the device is on Wi-Fi, mobile data,
/// or iOS Low Data Mode so streaming performance can adapt automatically.
@Observable
final class NetworkLinkMonitor: @unchecked Sendable {
  private(set) var current: NetworkLinkCondition = .unknown
  private(set) var isExpensive = false
  private(set) var isConstrained = false

  @ObservationIgnored private let monitor = NWPathMonitor()
  @ObservationIgnored private let queue = DispatchQueue(label: "com.jetcontrol.network-link", qos: .utility)

  init() {
    monitor.pathUpdateHandler = { [weak self] path in
      let condition = Self.classify(path)
      let expensive = path.isExpensive
      let constrained = path.isConstrained
      DispatchQueue.main.async {
        guard let self else { return }
        self.current = condition
        self.isExpensive = expensive
        self.isConstrained = constrained
      }
    }
    monitor.start(queue: queue)
  }

  deinit {
    monitor.cancel()
  }

  private static func classify(_ path: NWPath) -> NetworkLinkCondition {
    guard path.status == .satisfied else { return .offline }
    if path.isConstrained { return .lowData }
    if path.isExpensive || path.usesInterfaceType(.cellular) { return .cellular }
    if path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet) { return .wifi }
    return .unknown
  }
}
