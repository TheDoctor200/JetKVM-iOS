import Foundation

/// Short-lived status messages shown over the remote screen: connection changes,
/// mode switches, and what a gesture just did.
///
/// Only one toast shows at a time. A new one replaces the current one, which keeps
/// rapid events (a run of gestures, say) from piling up into a stack.
@Observable
final class SessionToastCenter {
  private(set) var current: SessionToast?

  @ObservationIgnored private var dismissTask: Task<Void, Never>?

  func show(_ toast: SessionToast) {
    dismissTask?.cancel()
    current = toast
    let duration = toast.duration
    let id = toast.id
    dismissTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: duration)
      guard !Task.isCancelled, let self, self.current?.id == id else { return }
      self.current = nil
    }
  }

  func show(
    _ title: String,
    detail: String? = nil,
    systemImage: String,
    style: SessionToast.Style = .neutral,
    duration: Duration = .seconds(2.2)
  ) {
    show(SessionToast(title: title, detail: detail, systemImage: systemImage, style: style, duration: duration))
  }

  func dismiss() {
    dismissTask?.cancel()
    current = nil
  }
}

/// One status message.
struct SessionToast: Identifiable, Equatable {
  enum Style: Equatable {
    case neutral
    case success
    case warning
    case failure
  }

  var id = UUID()
  var title: String
  var detail: String?
  var systemImage: String
  var style: Style = .neutral
  var duration: Duration = .seconds(2.2)
}
