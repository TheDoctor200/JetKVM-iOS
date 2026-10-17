import SwiftUI

enum SessionPanel: String, Identifiable {
  case keyboard, power, settings, terminal, virtualMedia, serial, network, macros, diagnostics
  var id: String { rawValue }

  var title: String {
    switch self {
    case .keyboard: return "Keyboard"
    case .power: return "Power"
    case .settings: return "Device Settings"
    case .terminal: return "Terminal"
    case .virtualMedia: return "Virtual Media"
    case .serial: return "Serial Console"
    case .network: return "Network"
    case .macros: return "Macros"
    case .diagnostics: return "Connection"
    }
  }
}

/// Immersive, full-bleed viewer for a remote screen: the video fills the display and
/// every control floats above it, fading away while you work.
struct KVMSessionView: View {
  @State var session: KVMSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorMode) private var colorMode

  enum DeviceOrientationState: String, CaseIterable, Identifiable {
    case auto = "Auto"
    case landscape = "Landscape"
    case portrait = "Portrait"

    var id: String { rawValue }

    var systemImage: String {
      switch self {
      case .auto: return "arrow.triangle.2.circlepath"
      case .landscape: return "rectangle.landscape.rotate"
      case .portrait: return "rectangle.portrait.rotate"
      }
    }
  }

  @State private var activePanel: SessionPanel?
  @State private var showDisconnectAlert = false
  @State private var controlsVisible = true
  @State private var controlsExplicitlyHidden = false
  @State private var isPanZoomMode = false
  @State private var orientationState: DeviceOrientationState = .auto
  @State private var showHint = false
  @State private var showCloudSignIn = false
  @State private var hideControlsTask: Task<Void, Never>?
  @ObservedObject private var gameController = GameControllerService.shared

  var body: some View {
    GeometryReader { proxy in
      let isLandscape = proxy.size.width > proxy.size.height

      ZStack {
        Color.black.ignoresSafeArea()

        screen
          .ignoresSafeArea()
          .onTapGesture {
            if !controlsVisible && !gameController.isVirtualGamepadVisible {
              withAnimation(.smooth(duration: 0.25)) {
                controlsExplicitlyHidden = false
                revealControls()
              }
            }
          }

        if session.manager.connectionState != .connected {
          // Once there is a picture, a blip in the connection shouldn't black the
          // whole screen out behind a near-opaque gradient — say so in a banner
          // and leave the last frame visible.
          if session.manager.renderedFrameCount > 0 {
            reconnectingBanner
              .transition(.move(edge: .top).combined(with: .opacity))
          } else {
            statusOverlay
              .transition(.opacity)
          }
        }

        if controlsVisible {
          controlsLayer(isLandscape: isLandscape, in: proxy.size)
            .environment(\.colorScheme, .dark)
            .tint(theme.controlTint(for: .dark))
            .transition(.opacity)
        } else if !gameController.isVirtualGamepadVisible {
          unhideButton(isLandscape: isLandscape)
        }

        if gameController.isVirtualGamepadVisible {
          XboxControllerOverlay(session: session, isLandscape: isLandscape, screenSize: proxy.size)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }

        if showHint && session.isConnected && !gameController.isVirtualGamepadVisible {
          gestureHint
        }
      }
    }
    .statusBarHidden(controlsVisible == false)
    .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
    .navigationBarHidden(true)
    .toolbar(.hidden, for: .navigationBar)
    .animation(.smooth(duration: 0.25), value: controlsVisible)
    .animation(.smooth, value: session.manager.connectionState)
    .sheet(item: $activePanel) { panel in
      panelSheet(for: panel)
    }
    .sheet(isPresented: $showCloudSignIn) {
      CloudSignInView(provider: session.device.cloudProvider) { succeeded in
        showCloudSignIn = false
        if succeeded { session.reconnect() }
      }
    }
    .alert("End this session?", isPresented: $showDisconnectAlert) {
      Button("Cancel", role: .cancel) {}
      Button("Disconnect", role: .destructive) { leave() }
    } message: {
      Text("The connection to \(session.device.name) will be closed.")
    }
    .alert("Another session took over", isPresented: takenOverBinding) {
      Button("Reconnect") {
        session.manager.acknowledgeTakeover()
        session.reconnect()
      }
      Button("Leave", role: .cancel) { leave() }
    } message: {
      Text("Someone else connected to this JetKVM, so this session was ended.")
    }
    .task {
      session.connect()
      showHintBriefly()
    }
    .onDisappear { AppDelegate.orientationLock = .all
    session.disconnect() }
    .onChange(of: session.manager.connectionState) { _, _ in
      session.updateLiveActivity()
      revealControls()
    }
    .onChange(of: session.manager.latencyMs) { _, _ in
      session.updateLiveActivity()
    }
  }

  // MARK: - Screen

  @ViewBuilder
  private var screen: some View {
    if session.manager.videoTrack != nil {
      KVMVideoView(
        session: session,
        preferences: session.preferences,
        isPanZoomMode: $isPanZoomMode,
        isGamepadActive: gameController.isVirtualGamepadVisible,
        onInteraction: handleUserInteraction
      )
      .overlay(alignment: .center) {
        if let message = session.manager.videoState.errorMessage {
          // The stream is fine; the HDMI source itself has nothing to show.
          noSignalBadge(message)
        } else if videoVerdict != .healthy && session.isConnected {
          NoPictureOverlay(verdict: videoVerdict) { activePanel = .diagnostics }
        }
      }
    } else {
      ZStack {
        Color.black
        if session.isConnected {
          NoPictureOverlay(verdict: videoVerdict) { activePanel = .diagnostics }
        }
      }
      .contentShape(Rectangle())
      .onTapGesture { handleUserInteraction() }
    }
  }

  private func noSignalBadge(_ message: String) -> some View {
    VStack(spacing: 10) {
      Image(systemName: "display.trianglebadge.exclamationmark")
        .font(.system(size: 32))
      Text(message)
        .font(.subheadline.weight(.medium))
      Text("Check the HDMI cable and that the computer is powered on.")
        .font(.caption)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
    .foregroundStyle(.white)
    .padding(24)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
    .padding(40)
  }

  // MARK: - Floating controls

  // MARK: - Floating controls

  private func controlsLayer(isLandscape: Bool, in size: CGSize) -> some View {
    VStack(spacing: 0) {
      topBar
      Spacer(minLength: 0)
      if isLandscape {
        HStack(alignment: .bottom) {
          bottomBar
            .frame(maxWidth: min(size.width * 0.55, 420))
          Spacer(minLength: 0)
          viewRail(isLandscape: true)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
      } else {
        HStack(alignment: .bottom) {
          Spacer(minLength: 0)
          viewRail(isLandscape: false)
        }
        .padding(.trailing, 12)
        .padding(.bottom, 8)
        bottomBar
      }
    }
  }

  private var topBar: some View {
    HStack(spacing: 12) {
      Button {
        if session.isConnected { showDisconnectAlert = true } else { leave() }
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 14, weight: .semibold))
          .frame(width: 44, height: 44)
          .floatingGlass(in: Circle())
      }
      .tint(.white)
      .accessibilityLabel("Close session")

      VStack(alignment: .leading, spacing: 2) {
        Text(session.device.name)
          .font(.subheadline.weight(.semibold))
          .lineLimit(1)
        HStack(spacing: 6) {
          Circle()
            .fill(statusColor)
            .frame(width: 6, height: 6)
          Text(session.statusMessage)
          if session.isConnected {
            if session.manager.latencyMs > 0 {
              Text("· \(session.manager.latencyMs) ms")
            }
            if session.manager.videoState.hasSignal {
              Text("· \(session.manager.videoState.resolutionLabel)")
            }
          }
        }
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.75))
        .lineLimit(1)
      }
      .foregroundStyle(.white)

      Spacer(minLength: 0)

      Menu {
        Picker("Pointer", selection: pointerModeBinding) {
          ForEach(PointerMode.allCases) { mode in
            Label(mode.label, systemImage: mode.systemImage).tag(mode)
          }
        }
        Divider()
        Button("Connection Diagnostics", systemImage: "stethoscope") { activePanel = .diagnostics }
        Button("Device Settings", systemImage: "gear") { activePanel = .settings }
        Button("Network", systemImage: "point.3.connected.trianglepath.dotted") { activePanel = .network }
        Button("Serial Console", systemImage: "cable.connector") { activePanel = .serial }
        Button("Terminal", systemImage: "terminal") { activePanel = .terminal }
        Divider()
        Button("Reconnect", systemImage: "arrow.clockwise") { session.reconnect() }
      } label: {
        Image(systemName: "ellipsis")
          .font(.system(size: 15, weight: .semibold))
          .frame(width: 44, height: 44)
          .floatingGlass(in: Circle())
      }
      .tint(.white)
      .accessibilityLabel("More options")
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .background {
      LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
        .ignoresSafeArea(edges: .top)
    }
  }

  /// Rail of view controls: 2-column grid in landscape to preserve screen height,
  /// single column in portrait.
  private func viewRail(isLandscape: Bool) -> some View {
    Group {
      if isLandscape {
        LazyVGrid(columns: [GridItem(.fixed(46)), GridItem(.fixed(46))], spacing: 8) {
          viewRailButtons
        }
        .padding(8)
        .floatingGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
      } else {
        VStack(spacing: 10) {
          viewRailButtons
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .floatingGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(.bottom, 8)
      }
    }
  }

  @ViewBuilder
  private var viewRailButtons: some View {
    railButton(
      systemImage: "rotate.right",
      label: "Rotate screen",
      caption: session.preferences.rotation.label,
      isActive: session.preferences.rotation != .none
    ) {
      withAnimation(.bouncy) { session.preferences.rotateClockwise() }
    }

    railButton(
      systemImage: session.preferences.fitMode.systemImage,
      label: session.preferences.fitMode == .fit ? "Fill the screen" : "Fit the whole screen",
      caption: session.preferences.fitMode.label,
      isActive: session.preferences.fitMode == .fill
    ) {
      withAnimation(.bouncy) { session.preferences.toggleFitMode() }
    }

    railButton(
      systemImage: isPanZoomMode ? "hand.draw.fill" : "hand.draw",
      label: isPanZoomMode ? "Return to pointer control" : "Pan and zoom the picture",
      caption: isPanZoomMode ? "Pan" : "Touch",
      isActive: isPanZoomMode
    ) {
      withAnimation(.bouncy) { isPanZoomMode.toggle() }
    }

    railButton(
      systemImage: orientationState.systemImage,
      label: "Orientation: \(orientationState.rawValue)",
      caption: orientationState.rawValue,
      isActive: orientationState != .auto
    ) {
      withAnimation(.bouncy) {
        cycleOrientation()
      }
    }

    railButton(
      systemImage: "eye.slash",
      label: "Hide Controls",
      caption: "Hide",
      isActive: false,
      autoReveal: false
    ) {
      hideControlsTask?.cancel()
      withAnimation(.bouncy) {
        controlsExplicitlyHidden = true
        controlsVisible = false
      }
    }

    railButton(
      systemImage: gameController.isVirtualGamepadVisible ? "gamecontroller.fill" : "gamecontroller",
      label: gameController.isVirtualGamepadVisible ? "Hide Gamepad" : "Show Gamepad",
      caption: "Gamepad",
      isActive: gameController.isVirtualGamepadVisible
    ) {
      withAnimation(.bouncy) {
        gameController.toggleVirtualGamepad(manager: session.manager)
      }
    }

    railButton(
      systemImage: "keyboard",
      label: "Keyboard",
      caption: "Keys",
      isActive: activePanel == .keyboard
    ) {
      activePanel = .keyboard
    }
  }

  private func cycleOrientation() {
    let nextState: DeviceOrientationState
    switch orientationState {
    case .auto:
      nextState = .landscape
    case .landscape:
      nextState = .portrait
    case .portrait:
      nextState = .auto
    }
    orientationState = nextState
    applyOrientation(nextState)
  }

  private func applyOrientation(_ state: DeviceOrientationState) {
    if #available(iOS 16.0, *) {
      guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
      let mask: UIInterfaceOrientationMask
      switch state {
      case .auto:
        mask = .all
      case .landscape:
        mask = .landscape
      case .portrait:
        mask = .portrait
      }
      AppDelegate.orientationLock = mask
      windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
      windowScene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
  }

  private func railButton(
    systemImage: String,
    label: String,
    caption: String,
    isActive: Bool,
    autoReveal: Bool = true,
    action: @escaping () -> Void
  ) -> some View {
    Button {
      action()
      if autoReveal {
        revealControls()
      }
    } label: {
      VStack(spacing: 3) {
        Image(systemName: systemImage)
          .font(.system(size: 18, weight: .medium))
          .frame(width: 34, height: 26)
        Text(caption)
          .font(.system(size: 10, weight: .medium))
      }
      .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.9)))
      .frame(width: 48)
      .contentShape(Rectangle())
    }
    .accessibilityLabel(label)
    .accessibilityValue(caption)
  }

  private var bottomBar: some View {
    HStack(spacing: 8) {
      bottomButton("bolt.fill", "Power", panel: .power)
      bottomButton("opticaldisc", "Virtual Media", panel: .virtualMedia)
      bottomButton("command", "Macros", panel: .macros)
      bottomButton("gearshape.fill", "Device Settings", panel: .settings)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 12)
    .floatingGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    .padding(.horizontal, 12)
    .padding(.bottom, 8)
  }

  private func bottomButton(_ systemImage: String, _ label: String, panel: SessionPanel) -> some View {
    let isActive = activePanel == panel
    return Button {
      activePanel = (activePanel == panel ? nil : panel)
      revealControls()
    } label: {
      VStack(spacing: 4) {
        Image(systemName: systemImage)
          .font(.system(size: 17, weight: .medium))
        Text(label)
          .font(.system(size: 10, weight: .medium))
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity)
      .foregroundStyle(isActive ? AnyShapeStyle(theme.controlTint(for: .dark)) : AnyShapeStyle(Color.white.opacity(0.92)))
      .contentShape(Rectangle())
    }
    .accessibilityLabel(label)
    .accessibilityAddTraits(isActive ? [.isSelected] : [])
  }

  // MARK: - Status

  private var statusOverlay: some View {
    ZStack {
      ThemeBackdrop(theme: theme, colorScheme: .dark, intensity: 1.1)
        .ignoresSafeArea()
        .opacity(0.97)

      VStack(spacing: 22) {
        switch session.manager.connectionState {
        case .authenticating, .connecting, .idle:
          connectingIndicator
        case .failed(let message):
          statusCard(
            icon: "exclamationmark.triangle.fill",
            tint: .red,
            title: "Can't connect",
            message: message,
            primary: ("Try Again", { session.reconnect() }),
            secondary: cloudSignInAction
          )
        case .disconnected:
          statusCard(
            icon: "wifi.slash",
            tint: .orange,
            title: "Disconnected",
            message: "The connection to \(session.device.name) dropped.",
            primary: ("Reconnect", { session.reconnect() })
          )
        case .connected:
          EmptyView()
        }
      }
      .padding(28)
    }
  }

  private var connectingIndicator: some View {
    VStack(spacing: 20) {
      ZStack {
        ForEach(0..<3, id: \.self) { ring in
          Circle()
            .stroke(theme.accent.opacity(0.22 - Double(ring) * 0.06), lineWidth: 1)
            .frame(width: CGFloat(110 + ring * 44), height: CGFloat(110 + ring * 44))
        }
        Image("JetKVMDevice")
          .resizable()
          .scaledToFill()
          .frame(width: 84, height: 84)
          .clipShape(Circle())
          .overlay(Circle().stroke(theme.accent.opacity(0.4), lineWidth: 2))
      }
      .frame(height: 210)

      Text(session.device.name)
        .font(.title3.weight(.semibold))
        .foregroundStyle(.white)

      Label(session.statusMessage, systemImage: session.device.connectionType.systemImage)
        .font(.caption)
        .foregroundStyle(theme.controlTint(for: .dark))
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(theme.accent.opacity(0.15), in: Capsule())

      CircleDashedIcon()
        .frame(width: 24, height: 24)
        .foregroundStyle(theme.controlTint(for: .dark))
    }
  }

  private func statusCard(
    icon: String,
    tint: Color,
    title: String,
    message: String,
    primary: (String, () -> Void),
    secondary: (String, () -> Void)? = nil
  ) -> some View {
    VStack(spacing: 16) {
      ZStack {
        Circle().fill(tint.opacity(0.15)).frame(width: 78, height: 78)
        Image(systemName: icon)
          .font(.system(size: 32))
          .foregroundStyle(tint)
      }
      Text(title)
        .font(.title3.weight(.bold))
        .foregroundStyle(.white)
      Text(message)
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.75))
        .multilineTextAlignment(.center)
        .padding(.horizontal, 12)

      VStack(spacing: 10) {
        Button(primary.0, action: primary.1)
          .buttonStyle(.borderedProminent)
          .tint(theme.prominentFill)
        if let secondary {
          Button(secondary.0, action: secondary.1)
            .buttonStyle(.bordered)
            .tint(theme.controlTint(for: .dark))
        }
        Button("Back to Devices") { leave() }
          .buttonStyle(.plain)
          .font(.subheadline)
          .foregroundStyle(.white.opacity(0.7))
      }
    }
  }

  private var gestureHint: some View {
    VStack {
      Spacer()
      HStack(spacing: 0) {
        hintChip("hand.tap", "Tap\nclick")
        hintDivider
        hintChip("hand.point.up.left", "Drag\nmove")
        hintDivider
        hintChip("hand.tap.fill", "2 fingers\nright click")
        hintDivider
        hintChip("arrow.up.and.down", "2-finger drag\nscroll")
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
      .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
      .padding(.horizontal, 24)
      .padding(.bottom, 130)
    }
    .allowsHitTesting(false)
    .transition(.opacity)
  }

  private var hintDivider: some View {
    Divider().frame(height: 28).padding(.horizontal, 6)
  }

  private func hintChip(_ systemImage: String, _ text: String) -> some View {
    VStack(spacing: 4) {
      Image(systemName: systemImage)
        .font(.system(size: 15))
        .foregroundStyle(theme.controlTint(for: .dark))
      Text(text)
        .font(.system(size: 10))
        .foregroundStyle(.white.opacity(0.75))
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
  }

  // MARK: - Panels

  private var effectivePanelScheme: ColorScheme {
    colorMode.colorScheme ?? colorScheme
  }

  @ViewBuilder
  private func panelSheet(for panel: SessionPanel) -> some View {
    NavigationStack {
      Group {
        switch panel {
        case .keyboard: KeyboardPanelView(session: session)
        case .power: PowerControlView(session: session)
        case .settings: DeviceSettingsView(session: session)
        case .terminal: TerminalView(session: session)
        case .virtualMedia: VirtualMediaView(session: session)
        case .serial: SerialConsoleView(session: session)
        case .network: NetworkManagementView(session: session)
        case .macros: MacroView(session: session)
        case .diagnostics: DiagnosticsView(session: session)
        }
      }
      .environment(\.theme, theme)
      .environment(\.colorScheme, effectivePanelScheme)
      .environment(\.colorMode, colorMode)
      .scrollContentBackground(.hidden)
      .background {
        ThemeBackdrop(theme: theme, colorScheme: effectivePanelScheme, intensity: 0.3)
          .ignoresSafeArea()
      }
      .navigationTitle(panel.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbarBackground(.hidden, for: .navigationBar)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { activePanel = nil }
        }
      }
    }
    .environment(\.theme, theme)
    .environment(\.colorScheme, effectivePanelScheme)
    .environment(\.colorMode, colorMode)
    .presentationBackground {
      ThemeBackdrop(theme: theme, colorScheme: effectivePanelScheme, intensity: 0.3)
    }
    .presentationDetents(panel == .keyboard ? [.height(300), .large] : [.medium, .large])
    // Keep the remote screen usable behind the keyboard panel. The detent named
    // here has to be one of the detents offered above.
    .presentationBackgroundInteraction(
      panel == .keyboard ? .enabled(upThrough: .height(300)) : .automatic
    )
    .presentationDragIndicator(.visible)
    .preferredColorScheme(colorMode.colorScheme)
    .tint(theme.controlTint(for: effectivePanelScheme))
  }

  // MARK: - Helpers

  private var reconnectingBanner: some View {
    VStack {
      HStack(spacing: 8) {
        CircleDashedIcon()
          .frame(width: 14, height: 14)
          .foregroundStyle(.white)
        Text(session.statusMessage)
          .font(.footnote.weight(.medium))
          .foregroundStyle(.white)
        Button("Retry") { session.reconnect() }
          .font(.footnote.weight(.semibold))
          .buttonStyle(.plain)
          .foregroundStyle(theme.controlTint(for: .dark))
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 9)
      .background(.ultraThinMaterial, in: Capsule())
      .padding(.top, 60)
      Spacer()
    }
  }

  /// A lapsed cloud account session can never be recovered by retrying, so the
  /// failure screen offers the sign-in directly instead of sending the user back
  /// out to the device list to find it.
  private var cloudSignInAction: (String, () -> Void)? {
    guard session.device.isCloud else { return nil }
    return ("Sign in to \(session.device.cloudProvider.name)", { showCloudSignIn = true })
  }

  private var videoVerdict: ConnectionDiagnostics.Verdict {
    session.manager.diagnostics.verdict(
      isConnected: session.isConnected,
      secondsSinceConnected: session.secondsSinceConnected,
      renderedFrames: session.manager.renderedFrameCount
    )
  }

  private var statusColor: Color {
    switch session.manager.connectionState {
    case .connected: return .green
    case .authenticating, .connecting: return .yellow
    case .disconnected, .failed: return .red
    case .idle: return .gray
    }
  }

  private var pointerModeBinding: Binding<PointerMode> {
    Binding(
      get: { session.preferences.pointerMode },
      set: { session.preferences.pointerMode = $0 }
    )
  }

  private var takenOverBinding: Binding<Bool> {
    Binding(
      get: { session.manager.wasTakenOver },
      set: { isPresented in
        if !isPresented { session.manager.acknowledgeTakeover() }
      }
    )
  }

  private func handleUserInteraction() {
    guard !controlsExplicitlyHidden else { return }
    revealControls()
  }

  private func unhideButton(isLandscape: Bool) -> some View {
    VStack {
      HStack {
        Spacer()
        Button {
          withAnimation(.bouncy) {
            controlsExplicitlyHidden = false
            revealControls()
          }
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "slider.horizontal.3")
              .font(.system(size: 13, weight: .semibold))
            Text("Controls")
              .font(.system(size: 12, weight: .medium))
          }
          .foregroundStyle(.white.opacity(0.92))
          .padding(.horizontal, 14)
          .padding(.vertical, 8)
          .floatingGlass(in: Capsule())
        }
        .padding(.trailing, 16)
        .padding(.top, isLandscape ? 20 : 54)
      }
      Spacer()
    }
    .transition(.opacity.combined(with: .scale(scale: 0.9)))
  }

  private func revealControls() {
    hideControlsTask?.cancel()
    if !controlsVisible { controlsVisible = true }
    hideControlsTask = Task {
      try? await Task.sleep(for: .seconds(4))
      guard !Task.isCancelled else { return }
      await MainActor.run {
        guard activePanel == nil, session.isConnected, !gameController.isVirtualGamepadVisible else { return }
        controlsVisible = false
      }
    }
  }

  private func showHintBriefly() {
    Task {
      try? await Task.sleep(for: .seconds(1))
      await MainActor.run { withAnimation { showHint = true } }
      try? await Task.sleep(for: .seconds(4))
      await MainActor.run { withAnimation { showHint = false } }
    }
  }

  private func leave() {
    AppDelegate.orientationLock = .all
    session.disconnect()
    dismiss()
  }
}

// MARK: - Terminal

struct TerminalView: View {
  let session: KVMSession
  @State private var command = ""

  var body: some View {
    VStack(spacing: 0) {
      ScrollViewReader { proxy in
        ScrollView {
          Text(session.terminalOutput.isEmpty ? "No output yet…" : session.terminalOutput)
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(
              session.terminalOutput.isEmpty
                ? AnyShapeStyle(.secondary)
                : AnyShapeStyle(Color.green)
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            .padding(12)
            .id("end")
        }
        .background(Color.black)
        .onChange(of: session.terminalOutput) { _, _ in
          withAnimation { proxy.scrollTo("end", anchor: .bottom) }
        }
      }

      Divider()

      HStack(spacing: 8) {
        Text("$")
          .foregroundStyle(.green)
          .font(.system(.body, design: .monospaced))
        TextField("Command…", text: $command)
          .autocorrectionDisabled()
          .textInputAutocapitalization(.never)
          .font(.system(.body, design: .monospaced))
          .onSubmit(send)
        Button("Send", systemImage: "arrow.up.circle.fill", action: send)
          .labelStyle(.iconOnly)
          .disabled(command.isEmpty)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .background(Color.black)
    }
  }

  private func send() {
    guard !command.isEmpty else { return }
    session.manager.sendToTerminal(command + "\n")
    command = ""
  }
}

// MARK: - Authentic Xbox Controller Overlay

struct XboxControllerOverlay: View {
  let session: KVMSession
  let isLandscape: Bool
  let screenSize: CGSize
  @ObservedObject private var gameController = GameControllerService.shared

  var body: some View {
    ZStack {
      if isLandscape {
        landscapeLayout
      } else {
        portraitLayout
      }
    }
    .ignoresSafeArea()
  }

  // MARK: - Landscape Layout
  // Handheld layout: controls docked on sides, remote game stream completely visible in center
  private var landscapeLayout: some View {
    VStack(spacing: 0) {
      // Top Center System Bar
      HStack {
        Spacer()
        xboxCenterConsole
        Spacer()
      }
      .padding(.top, 14)

      Spacer(minLength: 0)

      // Bottom Handheld Docked Wings
      HStack(alignment: .bottom, spacing: 0) {
        // Left Wing: LB/LT + Left Analog Stick + D-Pad
        leftWing
          .padding(.leading, 24)
          .padding(.bottom, 20)

        Spacer(minLength: 0)

        // Right Wing: RB/RT + ABXY Diamond + Right Camera Stick
        rightWing
          .padding(.trailing, 24)
          .padding(.bottom, 20)
      }
    }
  }

  // MARK: - Portrait Layout
  // Video on top, full Xbox controller deck on bottom
  private var portraitLayout: some View {
    VStack(spacing: 0) {
      Spacer()

      VStack(spacing: 12) {
        // Shoulder Bar + Center Console
        HStack(alignment: .center, spacing: 10) {
          HStack(spacing: 6) {
            XboxShoulderButton(title: "LB", sub: "Shift", color: .cyan) { pressed in
              gameController.sendKey(.leftShift, pressed: pressed)
            }
            XboxShoulderButton(title: "LT", sub: "Aim", color: .indigo) { pressed in
              gameController.sendMouseClick(button: .right, pressed: pressed)
            }
          }

          Spacer(minLength: 0)

          xboxCenterConsole

          Spacer(minLength: 0)

          HStack(spacing: 6) {
            XboxShoulderButton(title: "RT", sub: "Fire", color: .orange) { pressed in
              gameController.sendMouseClick(button: .left, pressed: pressed)
            }
            XboxShoulderButton(title: "RB", sub: "Ctrl", color: .purple) { pressed in
              gameController.sendKey(.leftCtrl, pressed: pressed)
            }
          }
        }
        .padding(.horizontal, 16)

        // Main Controller Face: Left Stick + D-Pad, ABXY + Right Stick
        HStack(alignment: .center, spacing: 20) {
          VStack(spacing: 14) {
            XboxAnalogStick(isLeft: true)
            XboxDpad()
          }

          Spacer(minLength: 0)

          VStack(spacing: 14) {
            XboxABXYDiamond()
            XboxCameraStick()
          }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
      }
      .padding(.top, 14)
      .background {
        RoundedRectangle(cornerRadius: 32, style: .continuous)
          .fill(Color(white: 0.08).opacity(0.88))
          .overlay(
            RoundedRectangle(cornerRadius: 32, style: .continuous)
              .stroke(Color.white.opacity(0.14), lineWidth: 1)
          )
          .shadow(color: .black.opacity(0.5), radius: 20, y: -5)
      }
    }
  }

  // MARK: - Wings (Landscape)

  private var leftWing: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        XboxShoulderButton(title: "LB", sub: "Shift", color: .cyan) { pressed in
          gameController.sendKey(.leftShift, pressed: pressed)
        }
        XboxShoulderButton(title: "LT", sub: "Aim", color: .indigo) { pressed in
          gameController.sendMouseClick(button: .right, pressed: pressed)
        }
      }

      HStack(alignment: .center, spacing: 14) {
        XboxAnalogStick(isLeft: true)
        XboxDpad()
      }
    }
    .padding(14)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 28, style: .continuous)
        .stroke(Color.white.opacity(0.18), lineWidth: 1)
    )
    .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
  }

  private var rightWing: some View {
    VStack(alignment: .trailing, spacing: 12) {
      HStack(spacing: 8) {
        XboxShoulderButton(title: "RT", sub: "Fire", color: .orange) { pressed in
          gameController.sendMouseClick(button: .left, pressed: pressed)
        }
        XboxShoulderButton(title: "RB", sub: "Ctrl", color: .purple) { pressed in
          gameController.sendKey(.leftCtrl, pressed: pressed)
        }
      }

      HStack(alignment: .center, spacing: 14) {
        XboxCameraStick()
        XboxABXYDiamond()
      }
    }
    .padding(14)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 28, style: .continuous)
        .stroke(Color.white.opacity(0.18), lineWidth: 1)
    )
    .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
  }

  // MARK: - Center Console (View, Xbox Jewel, Menu, Mode Switch, Dismiss)

  private var xboxCenterConsole: some View {
    HStack(spacing: 10) {
      // View Button (Two overlapping windows)
      XboxIconButton(systemImage: "rectangle.on.rectangle", label: "View") {
        gameController.pulseKey(.tab)
      }

      // Xbox Jewel Button (Glowing emblem)
      XboxJewelButton {
        gameController.pulseKey(.escape)
      }

      // Menu Button (Hamburger)
      XboxIconButton(systemImage: "line.3.horizontal", label: "Menu") {
        gameController.pulseKey(.escape)
      }

      // D-Pad Mode Toggle (WASD ⇄ Arrows)
      Button {
        withAnimation(.bouncy) {
          gameController.dpadMode = (gameController.dpadMode == .wasd ? .arrows : .wasd)
        }
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "arrow.triangle.swap")
            .font(.system(size: 10, weight: .bold))
          Text(gameController.dpadMode.rawValue)
            .font(.system(size: 11, weight: .bold, design: .rounded))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.18), in: Capsule())
        .foregroundStyle(.white)
      }

      // Close Overlay
      Button {
        withAnimation(.bouncy) {
          gameController.hideVirtualGamepad()
        }
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 12, weight: .bold))
          .foregroundStyle(.white.opacity(0.85))
          .frame(width: 28, height: 28)
          .background(Color.white.opacity(0.16), in: Circle())
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 6)
    .background(.ultraThinMaterial, in: Capsule())
    .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
  }
}

// MARK: - Xbox Analog Stick (Thumbstick with 360° input & L3)

struct XboxAnalogStick: View {
  let isLeft: Bool
  @State private var dragOffset: CGSize = .zero
  @State private var isPressing = false
  @ObservedObject private var gameController = GameControllerService.shared

  private let radius: CGFloat = 52
  private let thumbRadius: CGFloat = 32

  var body: some View {
    ZStack {
      // Outer Dish (Well)
      Circle()
        .fill(
          RadialGradient(
            colors: [Color(white: 0.16), Color(white: 0.07)],
            center: .center,
            startRadius: 5,
            endRadius: radius
          )
        )
        .frame(width: radius * 2, height: radius * 2)
        .overlay(
          Circle()
            .stroke(
              LinearGradient(
                colors: [Color.white.opacity(0.3), Color.white.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
              ),
              lineWidth: 1.5
            )
        )
        .shadow(color: .black.opacity(0.6), radius: 6, x: 0, y: 3)

      // Crosshair guide notches at 12, 3, 6, 9 o'clock
      ForEach([0, 90, 180, 270], id: \.self) { deg in
        Rectangle()
          .fill(Color.white.opacity(0.2))
          .frame(width: 1.5, height: 8)
          .offset(y: -(radius - 6))
          .rotationEffect(.degrees(Double(deg)))
      }

      // Thumbstick Cap
      ZStack {
        // Outer rim
        Circle()
          .fill(
            RadialGradient(
              colors: [Color(white: 0.32), Color(white: 0.15)],
              center: .center,
              startRadius: 2,
              endRadius: thumbRadius
            )
          )
          .frame(width: thumbRadius * 2, height: thumbRadius * 2)
          .overlay(
            Circle()
              .stroke(Color.white.opacity(0.35), lineWidth: 1)
          )

        // Concave inner thumb depression with textured border
        Circle()
          .fill(
            RadialGradient(
              colors: [Color(white: 0.1), Color(white: 0.22)],
              center: .center,
              startRadius: 0,
              endRadius: thumbRadius * 0.7
            )
          )
          .frame(width: thumbRadius * 1.4, height: thumbRadius * 1.4)
          .overlay(
            Circle()
              .stroke(Color.white.opacity(0.18), lineWidth: 1)
          )

        // Subtle directional crosshair in center
        Image(systemName: "plus")
          .font(.system(size: 11, weight: .light))
          .foregroundStyle(Color.white.opacity(0.4))

        // Stick Click indicator (L3)
        if isPressing {
          Circle()
            .fill(Color.white.opacity(0.25))
            .frame(width: thumbRadius * 2, height: thumbRadius * 2)
        }
      }
      .offset(dragOffset)
      .animation(.interactiveSpring(response: 0.12, dampingFraction: 0.75), value: dragOffset)
    }
    .frame(width: radius * 2, height: radius * 2)
    .gesture(
      DragGesture(minimumDistance: 0)
        .onChanged { value in
          let translation = value.translation
          let distance = hypot(translation.width, translation.height)
          let maxDist = radius - 14

          if distance > maxDist {
            let angle = atan2(translation.height, translation.width)
            dragOffset = CGSize(
              width: cos(angle) * maxDist,
              height: sin(angle) * maxDist
            )
          } else {
            dragOffset = translation
          }

          updateDirection(dx: dragOffset.width / maxDist, dy: dragOffset.height / maxDist)
        }
        .onEnded { _ in
          withAnimation(.spring(response: 0.22, dampingFraction: 0.65)) {
            dragOffset = .zero
          }
          gameController.sendDirection(up: false, down: false, left: false, right: false)
        }
    )
    .onTapGesture(count: 2) {
      // L3 / Stick Click (Sprint / Left Shift)
      UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
      isPressing = true
      gameController.pulseKey(.leftShift, durationMs: 150)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
        isPressing = false
      }
    }
  }

  private func updateDirection(dx: CGFloat, dy: CGFloat) {
    let deadzone: CGFloat = 0.25
    let magnitude = hypot(dx, dy)
    guard magnitude >= deadzone else {
      gameController.sendDirection(up: false, down: false, left: false, right: false)
      return
    }

    // Normalized angles allow 8-way directional mapping (including simultaneous diagonals)
    let up = dy < -0.38
    let down = dy > 0.38
    let left = dx < -0.38
    let right = dx > 0.38

    gameController.sendDirection(up: up, down: down, left: left, right: right)
  }
}

// MARK: - Xbox Camera Stick (Right Thumbstick with continuous mouse look & R3)

struct XboxCameraStick: View {
  @State private var dragOffset: CGSize = .zero
  @State private var isPressing = false
  @State private var timer: Timer? = nil
  @ObservedObject private var gameController = GameControllerService.shared

  private let radius: CGFloat = 52
  private let thumbRadius: CGFloat = 32

  var body: some View {
    ZStack {
      // Outer Dish (Well)
      Circle()
        .fill(
          RadialGradient(
            colors: [Color(white: 0.16), Color(white: 0.07)],
            center: .center,
            startRadius: 5,
            endRadius: radius
          )
        )
        .frame(width: radius * 2, height: radius * 2)
        .overlay(
          Circle()
            .stroke(
              LinearGradient(
                colors: [Color.white.opacity(0.3), Color.white.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
              ),
              lineWidth: 1.5
            )
        )
        .shadow(color: .black.opacity(0.6), radius: 6, x: 0, y: 3)

      // Crosshair guide notches
      ForEach([0, 90, 180, 270], id: \.self) { deg in
        Rectangle()
          .fill(Color.white.opacity(0.2))
          .frame(width: 1.5, height: 8)
          .offset(y: -(radius - 6))
          .rotationEffect(.degrees(Double(deg)))
      }

      // Thumbstick Cap
      ZStack {
        Circle()
          .fill(
            RadialGradient(
              colors: [Color(white: 0.32), Color(white: 0.15)],
              center: .center,
              startRadius: 2,
              endRadius: thumbRadius
            )
          )
          .frame(width: thumbRadius * 2, height: thumbRadius * 2)
          .overlay(
            Circle()
              .stroke(Color.white.opacity(0.35), lineWidth: 1)
          )

        Circle()
          .fill(
            RadialGradient(
              colors: [Color(white: 0.1), Color(white: 0.22)],
              center: .center,
              startRadius: 0,
              endRadius: thumbRadius * 0.7
            )
          )
          .frame(width: thumbRadius * 1.4, height: thumbRadius * 1.4)
          .overlay(
            Circle()
              .stroke(Color.white.opacity(0.18), lineWidth: 1)
          )

        Image(systemName: "camera.fill")
          .font(.system(size: 11, weight: .light))
          .foregroundStyle(Color.white.opacity(0.4))

        if isPressing {
          Circle()
            .fill(Color.white.opacity(0.25))
            .frame(width: thumbRadius * 2, height: thumbRadius * 2)
        }
      }
      .offset(dragOffset)
      .animation(.interactiveSpring(response: 0.12, dampingFraction: 0.75), value: dragOffset)
    }
    .frame(width: radius * 2, height: radius * 2)
    .gesture(
      DragGesture(minimumDistance: 0)
        .onChanged { value in
          let translation = value.translation
          let distance = hypot(translation.width, translation.height)
          let maxDist = radius - 14

          if distance > maxDist {
            let angle = atan2(translation.height, translation.width)
            dragOffset = CGSize(
              width: cos(angle) * maxDist,
              height: sin(angle) * maxDist
            )
          } else {
            dragOffset = translation
          }

          startCameraTimer()
        }
        .onEnded { _ in
          stopCameraTimer()
          withAnimation(.spring(response: 0.22, dampingFraction: 0.65)) {
            dragOffset = .zero
          }
        }
    )
    .onTapGesture(count: 2) {
      // R3 / Right Stick Click (Crouch / Left Ctrl)
      UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
      isPressing = true
      gameController.pulseKey(.leftCtrl, durationMs: 150)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
        isPressing = false
      }
    }
  }

  private func startCameraTimer() {
    guard timer == nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { _ in
      Task { @MainActor in
        let maxDist = radius - 14
        let sensitivity: CGFloat = 16.0
        let normX = dragOffset.width / maxDist
        let normY = dragOffset.height / maxDist

        let dx = Int8(clamping: Int(normX * sensitivity))
        let dy = Int8(clamping: Int(normY * sensitivity))

        if dx != 0 || dy != 0 {
          gameController.sendRelativeMouse(dx: dx, dy: dy)
        }
      }
    }
  }

  private func stopCameraTimer() {
    timer?.invalidate()
    timer = nil
  }
}

// MARK: - Xbox D-Pad

struct XboxDpad: View {
  @ObservedObject private var gameController = GameControllerService.shared

  var body: some View {
    ZStack {
      // Dish background
      Circle()
        .fill(Color(white: 0.14))
        .frame(width: 104, height: 104)
        .overlay(
          Circle().stroke(Color.white.opacity(0.16), lineWidth: 1.5)
        )
        .shadow(color: .black.opacity(0.4), radius: 6, y: 3)

      // Cross facets
      VStack(spacing: 0) {
        dpadFacet(direction: .up)
        HStack(spacing: 0) {
          dpadFacet(direction: .left)
          // Center concave basin
          Circle()
            .fill(Color(white: 0.1))
            .frame(width: 28, height: 28)
            .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 1))
          dpadFacet(direction: .right)
        }
        dpadFacet(direction: .down)
      }
    }
    .frame(width: 104, height: 104)
  }

  enum DpadDir { case up, down, left, right }

  @ViewBuilder
  private func dpadFacet(direction: DpadDir) -> some View {
    let key: HIDKeyCode = {
      switch (direction, gameController.dpadMode) {
      case (.up, .wasd): return .w
      case (.up, .arrows): return .upArrow
      case (.down, .wasd): return .s
      case (.down, .arrows): return .downArrow
      case (.left, .wasd): return .a
      case (.left, .arrows): return .leftArrow
      case (.right, .wasd): return .d
      case (.right, .arrows): return .rightArrow
      }
    }()

    let icon: String = {
      switch direction {
      case .up: return "chevron.up"
      case .down: return "chevron.down"
      case .left: return "chevron.left"
      case .right: return "chevron.right"
      }
    }()

    XboxDpadButton(key: key, icon: icon, direction: direction)
  }
}

struct XboxDpadButton: View {
  let key: HIDKeyCode
  let icon: String
  let direction: XboxDpad.DpadDir
  @State private var isPressed = false
  @ObservedObject private var gameController = GameControllerService.shared

  var body: some View {
    Image(systemName: icon)
      .font(.system(size: 14, weight: .heavy))
      .foregroundStyle(isPressed ? Color.white : Color.white.opacity(0.85))
      .frame(width: isHorizontal ? 36 : 28, height: isHorizontal ? 28 : 36)
      .background(
        isPressed ? Color.white.opacity(0.35) : Color.white.opacity(0.1),
        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
      )
      .scaleEffect(isPressed ? 0.92 : 1.0)
      .simultaneousGesture(
        DragGesture(minimumDistance: 0)
          .onChanged { _ in
            if !isPressed {
              isPressed = true
              UIImpactFeedbackGenerator(style: .light).impactOccurred()
              gameController.sendKey(key, pressed: true)
            }
          }
          .onEnded { _ in
            if isPressed {
              isPressed = false
              gameController.sendKey(key, pressed: false)
            }
          }
      )
  }

  private var isHorizontal: Bool {
    direction == .left || direction == .right
  }
}

// MARK: - Xbox ABXY Diamond Action Cluster

struct XboxABXYDiamond: View {
  var body: some View {
    VStack(spacing: 4) {
      XboxJewelActionButton(
        key: .tab,
        letter: "Y",
        hint: "Tab",
        baseColor: Color(red: 0.98, green: 0.75, blue: 0.1)
      )

      HStack(spacing: 14) {
        XboxJewelActionButton(
          key: .e,
          letter: "X",
          hint: "E",
          baseColor: Color(red: 0.2, green: 0.5, blue: 1.0)
        )

        XboxJewelActionButton(
          key: .escape,
          letter: "B",
          hint: "Esc",
          baseColor: Color(red: 0.95, green: 0.25, blue: 0.25)
        )
      }

      XboxJewelActionButton(
        key: .space,
        letter: "A",
        hint: "Space",
        baseColor: Color(red: 0.15, green: 0.85, blue: 0.35)
      )
    }
    .padding(6)
  }
}

struct XboxJewelActionButton: View {
  let key: HIDKeyCode
  let letter: String
  let hint: String
  let baseColor: Color
  @State private var isPressed = false
  @ObservedObject private var gameController = GameControllerService.shared

  var body: some View {
    VStack(spacing: 0) {
      Text(letter)
        .font(.system(size: 19, weight: .black, design: .rounded))
        .foregroundStyle(isPressed ? Color.white : baseColor)
        .shadow(color: baseColor.opacity(isPressed ? 0.9 : 0.4), radius: 4)
      Text(hint)
        .font(.system(size: 8, weight: .bold, design: .monospaced))
        .foregroundStyle(Color.white.opacity(0.65))
    }
    .frame(width: 44, height: 44)
    .background(
      RadialGradient(
        colors: [
          isPressed ? baseColor.opacity(0.85) : Color(white: 0.22),
          isPressed ? baseColor.opacity(0.5) : Color(white: 0.1)
        ],
        center: .center,
        startRadius: 2,
        endRadius: 22
      ),
      in: Circle()
    )
    .overlay(
      Circle()
        .stroke(
          isPressed ? baseColor : Color.white.opacity(0.25),
          lineWidth: 1.8
        )
    )
    .shadow(color: isPressed ? baseColor.opacity(0.7) : .black.opacity(0.4), radius: 6, y: 2)
    .scaleEffect(isPressed ? 0.9 : 1.0)
    .animation(.spring(response: 0.14, dampingFraction: 0.7), value: isPressed)
    .simultaneousGesture(
      DragGesture(minimumDistance: 0)
        .onChanged { _ in
          if !isPressed {
            isPressed = true
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            gameController.sendKey(key, pressed: true)
          }
        }
        .onEnded { _ in
          if isPressed {
            isPressed = false
            gameController.sendKey(key, pressed: false)
          }
        }
    )
  }
}

// MARK: - Xbox Shoulder Buttons & Triggers

struct XboxShoulderButton: View {
  let title: String
  let sub: String
  let color: Color
  let onTrigger: (Bool) -> Void
  @State private var isPressed = false

  var body: some View {
    HStack(spacing: 5) {
      Text(title)
        .font(.system(size: 12, weight: .heavy, design: .rounded))
      Text(sub)
        .font(.system(size: 9, weight: .bold))
        .opacity(0.7)
    }
    .foregroundStyle(isPressed ? Color.white : color)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(
      isPressed ? color.opacity(0.6) : Color.white.opacity(0.12),
      in: RoundedRectangle(cornerRadius: 10, style: .continuous)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .stroke(isPressed ? color : Color.white.opacity(0.2), lineWidth: 1)
    )
    .scaleEffect(isPressed ? 0.92 : 1.0)
    .animation(.spring(response: 0.12, dampingFraction: 0.7), value: isPressed)
    .simultaneousGesture(
      DragGesture(minimumDistance: 0)
        .onChanged { _ in
          if !isPressed {
            isPressed = true
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onTrigger(true)
          }
        }
        .onEnded { _ in
          if isPressed {
            isPressed = false
            onTrigger(false)
          }
        }
    )
  }
}

// MARK: - Xbox Jewel & Icon Buttons

struct XboxJewelButton: View {
  let action: () -> Void
  @State private var isPressed = false

  var body: some View {
    Button {
      UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
      action()
    } label: {
      ZStack {
        Circle()
          .fill(
            RadialGradient(
              colors: [Color(white: 0.28), Color(white: 0.1)],
              center: .center,
              startRadius: 2,
              endRadius: 18
            )
          )
          .frame(width: 36, height: 36)
          .overlay(
            Circle().stroke(Color.green.opacity(0.8), lineWidth: 1.5)
          )
          .shadow(color: Color.green.opacity(0.6), radius: 5)

        Image(systemName: "logo.xbox")
          .font(.system(size: 20, weight: .semibold))
          .foregroundStyle(.green)
      }
    }
    .buttonStyle(.plain)
    .scaleEffect(isPressed ? 0.88 : 1.0)
  }
}

struct XboxIconButton: View {
  let systemImage: String
  let label: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(Color.white.opacity(0.9))
        .frame(width: 30, height: 30)
        .background(Color.white.opacity(0.14), in: Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }
}
