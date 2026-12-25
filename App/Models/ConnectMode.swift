import Foundation

/// How one connection starts, chosen from a device card's menu. Anything other
/// than `.saved` applies to that session only; the device's saved options stay
/// as they were for next time.
enum ConnectMode: String, CaseIterable, Identifiable {
  /// The device's own saved options.
  case saved
  /// Ultra Performance streaming, even if the device normally uses Standard.
  case ultraPerformance
  /// View only: the picture is live but nothing is sent to the computer.
  case observe

  var id: String { rawValue }

  var title: String {
    switch self {
    case .saved: return "Connect"
    case .ultraPerformance: return "Connect with Ultra Performance"
    case .observe: return "Connect in Observe Mode"
    }
  }

  var systemImage: String {
    switch self {
    case .saved: return "play.fill"
    case .ultraPerformance: return "bolt.horizontal.fill"
    case .observe: return "eye"
    }
  }
}
