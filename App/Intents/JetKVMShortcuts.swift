import AppIntents

/// Phrases Siri and Spotlight understand without any setup.
struct JetKVMShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: ConnectDeviceIntent(),
      phrases: [
        "Connect to \(\.$target) with \(.applicationName)",
        "Open \(\.$target) in \(.applicationName)",
        "Connect with \(.applicationName)"
      ],
      shortTitle: "Connect",
      systemImageName: "display"
    )
  }

  static let shortcutTileColor: ShortcutTileColor = .navy
}
