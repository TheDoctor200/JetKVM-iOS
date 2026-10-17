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

  @State private var activePanel: SessionPanel?
  @State private var showDisconnectAlert = false
  @State private var controlsVisible = true
  @State private var controlsExplicitlyHidden = false
  @State private var isPanZoomMode = false
  @State private var orientationLocked = false
  @State private var showHint = false
  @State private var showCloudSignIn = false
  @State private var hideControlsTask: Task<Void, Never>?
  @ObservedObject private var gameController = GameControllerService.shared

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()

      screen
        .ignoresSafeArea()
        .onTapGesture {
          if !controlsVisible {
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
        controlsLayer
          .environment(\.colorScheme, .dark)
          .tint(theme.controlTint(for: .dark))
          .transition(.opacity)
      } else if !gameController.isVirtualGamepadVisible {
        unhideButton
      }

      if gameController.isVirtualGamepadVisible {
        VirtualGamepadOverlay(session: session)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }

      if showHint && session.isConnected {
        gestureHint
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

  private var controlsLayer: some View {
    VStack(spacing: 0) {
      topBar
      Spacer(minLength: 0)
      HStack(alignment: .bottom) {
        Spacer(minLength: 0)
        viewRail
      }
      .padding(.trailing, 12)
      bottomBar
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

  /// Vertical stack of view controls along the trailing edge, the way short-form
  /// video players place their actions.
  private var viewRail: some View {
    VStack(spacing: 10) {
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
        systemImage: orientationLocked ? "lock.rotation" : "lock.rotation.open",
        label: orientationLocked ? "Unlock Orientation" : "Lock Orientation",
        caption: orientationLocked ? "Locked" : "Auto",
        isActive: orientationLocked
      ) {
        withAnimation(.bouncy) {
          orientationLocked.toggle()
          // SwiftUI doesn't have a direct lock, but setting this might be enough if we just want a visual toggle
          // Real orientation lock uses GeometryPreferences in iOS 16+.
          if #available(iOS 16.0, *) {
            if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
              if orientationLocked {
                let mask = windowScene.interfaceOrientation.isLandscape ? UIInterfaceOrientationMask.landscape : UIInterfaceOrientationMask.portrait
                AppDelegate.orientationLock = mask
                windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
              } else {
                AppDelegate.orientationLock = .all
                windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .all))
              }
            }
          }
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
    .padding(.vertical, 12)
    .padding(.horizontal, 8)
    .floatingGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    .padding(.bottom, 8)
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

  private var unhideButton: some View {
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
        .padding(.top, 54)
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

// MARK: - Virtual Gamepad Overlay

struct VirtualGamepadOverlay: View {
  let session: KVMSession
  @ObservedObject private var gameController = GameControllerService.shared
  @Environment(\.theme) private var theme

  var body: some View {
    VStack(spacing: 0) {
      topShoulderBar

      Spacer()

      HStack(alignment: .bottom) {
        leftDpadCluster
        Spacer()
        rightActionCluster
      }
      .padding(.horizontal, 24)
      .padding(.bottom, 24)
    }
    .background(Color.clear)
    .ignoresSafeArea(edges: .bottom)
  }

  private var topShoulderBar: some View {
    HStack(spacing: 12) {
      // Left bumpers / triggers
      HStack(spacing: 6) {
        VirtualTriggerButton(key: .leftShift, label: "LB", hint: "Shift", color: .cyan)
        VirtualTriggerButton(key: .leftAlt, label: "LT", hint: "Alt", color: .indigo)
      }

      Spacer()

      // Center controls: mode switcher, select & start
      HStack(spacing: 8) {
        Button {
          withAnimation(.bouncy) {
            gameController.dpadMode = (gameController.dpadMode == .wasd ? .arrows : .wasd)
          }
        } label: {
          HStack(spacing: 4) {
            Image(systemName: "arrow.triangle.swap")
              .font(.system(size: 11, weight: .bold))
            Text(gameController.dpadMode.rawValue)
              .font(.system(size: 11, weight: .bold, design: .rounded))
          }
          .padding(.horizontal, 8)
          .padding(.vertical, 5)
          .background(Color.white.opacity(0.18), in: Capsule())
          .foregroundStyle(.white)
        }

        VirtualPillButton(key: .tab, label: "SELECT")
        VirtualPillButton(key: .enter, label: "START")
      }

      Spacer()

      // Right bumpers / triggers & close button
      HStack(spacing: 6) {
        VirtualTriggerButton(key: .space, label: "RT", hint: "Space", color: .orange)
        VirtualTriggerButton(key: .leftCtrl, label: "RB", hint: "Ctrl", color: .purple)

        Button {
          withAnimation(.bouncy) {
            gameController.hideVirtualGamepad()
          }
        } label: {
          Image(systemName: "xmark")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white.opacity(0.85))
            .frame(width: 30, height: 30)
            .background(Color.white.opacity(0.16), in: Circle())
        }
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 8)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    .padding(.horizontal, 16)
    .padding(.top, 10)
  }

  private var leftDpadCluster: some View {
    VStack(spacing: 6) {
      VirtualDirectionButton(
        key: gameController.dpadMode == .wasd ? .w : .upArrow,
        systemImage: "chevron.up",
        label: gameController.dpadMode == .wasd ? "W" : "Up"
      )

      HStack(spacing: 16) {
        VirtualDirectionButton(
          key: gameController.dpadMode == .wasd ? .a : .leftArrow,
          systemImage: "chevron.left",
          label: gameController.dpadMode == .wasd ? "A" : "Left"
        )

        Circle()
          .fill(Color.white.opacity(0.12))
          .frame(width: 24, height: 24)

        VirtualDirectionButton(
          key: gameController.dpadMode == .wasd ? .d : .rightArrow,
          systemImage: "chevron.right",
          label: gameController.dpadMode == .wasd ? "D" : "Right"
        )
      }

      VirtualDirectionButton(
        key: gameController.dpadMode == .wasd ? .s : .downArrow,
        systemImage: "chevron.down",
        label: gameController.dpadMode == .wasd ? "S" : "Down"
      )
    }
    .padding(14)
    .background(.ultraThinMaterial, in: Circle())
    .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 1))
  }

  private var rightActionCluster: some View {
    VStack(spacing: 6) {
      VirtualActionButton(key: .tab, label: "Y", subtext: "Tab", color: .yellow)

      HStack(spacing: 18) {
        VirtualActionButton(key: .e, label: "X", subtext: "E", color: .blue)
        VirtualActionButton(key: .escape, label: "B", subtext: "Esc", color: .red)
      }

      VirtualActionButton(key: .space, label: "A", subtext: "Space", color: .green)
    }
    .padding(14)
    .background(.ultraThinMaterial, in: Circle())
    .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 1))
  }
}

struct VirtualDirectionButton: View {
  let key: HIDKeyCode
  let systemImage: String
  let label: String
  @State private var isPressed = false
  @ObservedObject private var gameController = GameControllerService.shared

  var body: some View {
    Image(systemName: systemImage)
      .font(.system(size: 19, weight: .bold))
      .foregroundStyle(isPressed ? Color.white : Color.white.opacity(0.9))
      .frame(width: 48, height: 48)
      .background(isPressed ? Color.white.opacity(0.35) : Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      .scaleEffect(isPressed ? 0.9 : 1.0)
      .animation(.spring(response: 0.15, dampingFraction: 0.7), value: isPressed)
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

struct VirtualActionButton: View {
  let key: HIDKeyCode
  let label: String
  let subtext: String
  let color: Color
  @State private var isPressed = false
  @ObservedObject private var gameController = GameControllerService.shared

  var body: some View {
    VStack(spacing: 1) {
      Text(label)
        .font(.system(size: 19, weight: .heavy, design: .rounded))
      Text(subtext)
        .font(.system(size: 8, weight: .semibold, design: .rounded))
        .opacity(0.7)
    }
    .foregroundStyle(isPressed ? color : Color.white)
    .frame(width: 48, height: 48)
    .background(isPressed ? color.opacity(0.35) : Color.white.opacity(0.14), in: Circle())
    .overlay(Circle().stroke(isPressed ? color : Color.white.opacity(0.25), lineWidth: 1.5))
    .scaleEffect(isPressed ? 0.88 : 1.0)
    .animation(.spring(response: 0.15, dampingFraction: 0.7), value: isPressed)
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

struct VirtualTriggerButton: View {
  let key: HIDKeyCode
  let label: String
  let hint: String
  let color: Color
  @State private var isPressed = false
  @ObservedObject private var gameController = GameControllerService.shared

  var body: some View {
    HStack(spacing: 4) {
      Text(label)
        .font(.system(size: 11, weight: .bold, design: .rounded))
      Text(hint)
        .font(.system(size: 9, weight: .medium))
        .opacity(0.65)
    }
    .foregroundStyle(isPressed ? color : Color.white)
    .padding(.horizontal, 9)
    .padding(.vertical, 7)
    .background(isPressed ? color.opacity(0.3) : Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    .scaleEffect(isPressed ? 0.92 : 1.0)
    .animation(.spring(response: 0.15, dampingFraction: 0.7), value: isPressed)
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
}

struct VirtualPillButton: View {
  let key: HIDKeyCode
  let label: String
  @State private var isPressed = false
  @ObservedObject private var gameController = GameControllerService.shared

  var body: some View {
    Text(label)
      .font(.system(size: 10, weight: .bold, design: .rounded))
      .foregroundStyle(isPressed ? Color.accentColor : Color.white.opacity(0.9))
      .padding(.horizontal, 9)
      .padding(.vertical, 6)
      .background(isPressed ? Color.white.opacity(0.3) : Color.white.opacity(0.12), in: Capsule())
      .scaleEffect(isPressed ? 0.92 : 1.0)
      .animation(.spring(response: 0.15, dampingFraction: 0.7), value: isPressed)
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
}
