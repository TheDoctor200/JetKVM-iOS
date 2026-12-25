import ActivityKit
import Foundation

/// The Live Activity for an open session, on the Lock Screen and in the
/// Dynamic Island. Fixed details live in the attributes; the state holds only
/// what changes during the session.
struct KVMConnectionAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var phase: SessionPhase
    var latencyMs: Int = 0
    /// The computer's output, such as "1920×1080".
    var resolution: String?
    var frameRate: Int = 0
    var isUltra = false
    var isObserveOnly = false
    var reconnectAttempt = 0
    var maxReconnectAttempts = 3
    /// When the picture came up, which drives the session timer.
    var connectedSince: Date?
    /// When the app went to the background, which freezes the session time.
    var pausedAt: Date?
    var endedAt: Date?
  }

  var deviceName: String
  var deviceId: String
  var deviceSymbol: String
  var connectionTypeName: String
  var connectionSymbol: String
}

enum SessionPhase: String, Codable, Hashable {
  case connecting
  case live
  case reconnecting
  /// The app is in the background, where iOS pauses the stream.
  case paused
  case ended
  case failed

  var label: String {
    switch self {
    case .connecting: return "Connecting"
    case .live: return "Live"
    case .reconnecting: return "Reconnecting"
    case .paused: return "Paused"
    case .ended: return "Ended"
    case .failed: return "Connection lost"
    }
  }

  var systemImage: String {
    switch self {
    case .connecting: return "antenna.radiowaves.left.and.right"
    case .live: return "dot.radiowaves.left.and.right"
    case .reconnecting: return "arrow.triangle.2.circlepath"
    case .paused: return "pause.fill"
    case .ended: return "checkmark"
    case .failed: return "wifi.exclamationmark"
    }
  }

  var isActive: Bool { self == .live }
}

/// How a round-trip time feels to use, for coloring latency readouts.
enum LatencyQuality: Equatable {
  case excellent, good, fair, poor, unknown

  init(milliseconds: Int) {
    switch milliseconds {
    case ..<1: self = .unknown
    case ..<40: self = .excellent
    case ..<100: self = .good
    case ..<200: self = .fair
    default: self = .poor
    }
  }

  /// Filled bars out of four.
  var bars: Int {
    switch self {
    case .excellent: return 4
    case .good: return 3
    case .fair: return 2
    case .poor: return 1
    case .unknown: return 0
    }
  }
}
