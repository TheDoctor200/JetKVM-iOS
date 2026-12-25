import Foundation

/// How the session balances stream clarity, responsiveness, and bandwidth.
enum StreamPerformanceMode: String, CaseIterable, Identifiable, Codable {
  /// Uses the JetKVM device's own quality setting and standard frame pacing.
  case standard
  /// Tunes stream quality and frame delivery for sharp, low-latency streaming
  /// over both low mobile data and Wi-Fi, adapting in real time to link health.
  case ultra

  var id: String { rawValue }

  var title: String {
    switch self {
    case .standard: return "Standard"
    case .ultra: return "Ultra Performance"
    }
  }

  var shortTitle: String {
    switch self {
    case .standard: return "Standard"
    case .ultra: return "Ultra"
    }
  }

  var detail: String {
    switch self {
    case .standard:
      return "Uses the device's saved stream quality and standard frame pacing"
    case .ultra:
      return "High-quality, low-latency streaming tuned for low mobile data and Wi-Fi"
    }
  }

  var systemImage: String {
    switch self {
    case .standard: return "gauge.with.dots.needle.33percent"
    case .ultra: return "bolt.horizontal.fill"
    }
  }
}
