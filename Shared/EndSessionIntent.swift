import ActivityKit
import AppIntents
import Foundation

extension Notification.Name {
  /// Posted in the app when the Live Activity's End button is pressed.
  static let jetKVMEndSessionRequested = Notification.Name("JetKVMEndSessionRequested")
}

/// The End button on the Live Activity. It runs in the app's process, which
/// closes the session; ending the activities here as well covers the case
/// where the app was no longer holding a session.
struct EndSessionIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "End JetKVM Session"
  static var description = IntentDescription("Closes the open remote session.")
  static var isDiscoverable = false

  init() {}

  func perform() async throws -> some IntentResult {
    await MainActor.run {
      NotificationCenter.default.post(name: .jetKVMEndSessionRequested, object: nil)
    }
    for activity in Activity<KVMConnectionAttributes>.activities {
      var state = activity.content.state
      state.phase = .ended
      state.endedAt = state.endedAt ?? .now
      await activity.end(.init(state: state, staleDate: nil), dismissalPolicy: .immediate)
    }
    return .result()
  }
}
