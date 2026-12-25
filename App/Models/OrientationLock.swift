import UIKit

/// Which way the device's own interface may turn during a session.
enum OrientationLock: String, CaseIterable, Identifiable {
  case auto = "Auto"
  case landscape = "Landscape"
  case portrait = "Portrait"

  var id: String { rawValue }

  var title: String {
    switch self {
    case .auto: return "Rotate Freely"
    case .landscape: return "Lock to Landscape"
    case .portrait: return "Lock to Portrait"
    }
  }

  var systemImage: String {
    switch self {
    case .auto: return "lock.rotation.open"
    case .landscape: return "rectangle.landscape.rotate"
    case .portrait: return "rectangle.portrait.rotate"
    }
  }

  var mask: UIInterfaceOrientationMask {
    switch self {
    case .auto: return .all
    case .landscape: return .landscape
    case .portrait: return .portrait
    }
  }
}
