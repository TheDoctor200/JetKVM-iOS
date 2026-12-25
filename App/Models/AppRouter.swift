import Foundation

/// Where something outside the app's own screens asked to go: a widget, the
/// Live Activity, or a Siri or Shortcuts action. The home screen picks it up
/// and clears it.
@Observable
@MainActor
final class AppRouter {
  static let shared = AppRouter()

  var pendingLink: AppDeepLink?
}
