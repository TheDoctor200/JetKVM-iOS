import SwiftUI

extension NetworkLinkCondition {
  /// The colour used for this link in performance visuals.
  func accentColor(default tint: Color) -> Color {
    switch self {
    case .wifi, .unknown: return tint
    case .cellular: return .orange
    case .lowData: return .green
    case .offline: return .red
    }
  }
}
