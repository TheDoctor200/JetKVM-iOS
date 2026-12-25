import AppIntents

/// Opens JetKVM and connects to a saved device, from Siri, Shortcuts,
/// Spotlight, or the Action Button.
struct ConnectDeviceIntent: OpenIntent {
  static let title: LocalizedStringResource = "Connect to Device"
  static let description = IntentDescription("Opens JetKVM and connects to the chosen device.")

  @Parameter(title: "Device")
  var target: KVMDeviceEntity

  static var parameterSummary: some ParameterSummary {
    Summary("Connect to \(\.$target)")
  }

  init() {}

  init(device: KVMDeviceEntity) {
    target = device
  }

  @MainActor
  func perform() async throws -> some IntentResult {
    AppRouter.shared.pendingLink = .session(deviceID: target.id)
    return .result()
  }
}
