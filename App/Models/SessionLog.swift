import Foundation

/// Timestamped record of what happened while setting up a session.
///
/// A black picture can come from any stage of the pipeline, and the stages are
/// invisible from the outside. This keeps the sequence so it can be read back
/// (and copied out) after the fact.
@Observable
final class SessionLog {
  struct Entry: Identifiable, Equatable {
    let id = UUID()
    var time: Date
    var stage: Stage
    var message: String

    var label: String {
      let formatter = DateFormatter()
      formatter.dateFormat = "HH:mm:ss.SSS"
      return formatter.string(from: time)
    }
  }

  enum Stage: String, Equatable {
    case signaling = "Signaling"
    case negotiation = "Negotiation"
    case media = "Media"
    case input = "Input"
    case problem = "Problem"

    var systemImage: String {
      switch self {
      case .signaling: return "antenna.radiowaves.left.and.right"
      case .negotiation: return "arrow.left.arrow.right"
      case .media: return "play.rectangle"
      case .input: return "keyboard"
      case .problem: return "exclamationmark.triangle"
      }
    }
  }

  private(set) var entries: [Entry] = []

  /// Keeps memory bounded on a long session.
  private let limit = 200

  func record(_ stage: Stage, _ message: String) {
    #if DEBUG
    // Mirrored to the console in debug builds, so a session can be followed
    // from the run log as well as from Connection Info.
    NSLog("%@", "[JetKVM \(stage.rawValue)] \(message)")
    #endif
    entries.append(Entry(time: Date(), stage: stage, message: message))
    if entries.count > limit {
      entries.removeFirst(entries.count - limit)
    }
  }

  func clear() {
    entries.removeAll()
  }

  /// Plain text for sharing, newest last.
  var transcript: String {
    entries
      .map { "\($0.label)  [\($0.stage.rawValue)] \($0.message)" }
      .joined(separator: "\n")
  }
}

/// Facts about the running environment that change what video can do.
enum RuntimeEnvironment {
  /// Identifies the runtime without assuming its video decoder capabilities.
  static var isSimulator: Bool {
    #if targetEnvironment(simulator)
    return true
    #else
    return false
    #endif
  }

}
