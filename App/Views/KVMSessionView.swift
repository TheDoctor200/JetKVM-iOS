import SwiftUI

enum SessionPanel: String, Identifiable {
  case keyboard, power, settings, terminal, virtualMedia, serial, network, macros, diagnostics, gestureGuide
  case display, options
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
    case .gestureGuide: return "Gesture Guide"
    case .display: return "Display"
    case .options: return "More"
    }
  }
}

/// Immersive, full-bleed viewer for a remote screen: the video fills the display and
/// a single compact control bar floats above it, folding away while you work.
struct KVMSessionView: View {
  @State var session: KVMSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorMode) private var colorMode
  @Environment(\.scenePhase) private var scenePhase

  @State private var activePanel: SessionPanel?
  @State private var showDisconnectAlert = false
  @State private var barState: ControlBarState = .expanded
  /// The edge the control bar sits on. It moves to the other edge when the
  /// cursor comes near, so it never covers what you're working on.
  @State private var barEdge: VerticalEdge = .bottom
  @State private var isPanZoomMode = false
  @State private var orientationLock: OrientationLock = .auto
  @State private var showCloudSignIn = false
  @State private var collapseTask: Task<Void, Never>?
  @State private var isBarMenuOpen = false
  /// An action picked inside a sheet that has to wait until the sheet is gone,
  /// such as a screenshot (which presents its own sheet) or hiding the controls.
  @State private var actionAfterDismiss: SessionControlAction?
  @State private var screenController = KVMScreenController()
  @State private var isSoftKeyboardVisible = false
  @State private var screenshot: CapturedScreenshot?
  @AppStorage("hasSeenGestureGuide") private var hasSeenGestureGuide = false
  @ObservedObject private var gameController = GameControllerService.shared

  /// How long the expanded bar waits, untouched, before folding to its handle.
  private static let autoCollapseDelay: Duration = .seconds(5)

  var body: some View {
    GeometryReader { proxy in
      ZStack {
        Color.black.ignoresSafeArea()

        screen
          .ignoresSafeArea()

        RotatedControlsContainer(rotation: controlRotation, safeAreaInsets: proxy.safeAreaInsets) { size, insets in
          overlays(size: size, insets: insets)
        }
        .animation(.smooth(duration: 0.45), value: controlRotation)
      }
    }
    .statusBarHidden(barState != .expanded || controlRotation != .none)
    .persistentSystemOverlays(barState == .expanded ? .automatic : .hidden)
    .navigationBarHidden(true)
    .toolbar(.hidden, for: .navigationBar)
    .animation(.bouncy(duration: 0.4), value: barState)
    .animation(.bouncy(duration: 0.45), value: barEdge)
    .animation(.smooth, value: session.manager.connectionState)
    .animation(.bouncy(duration: 0.45), value: session.toasts.current)
    .animation(.snappy, value: session.preferences.showsPerformanceOverlay)
    .animation(.bouncy, value: session.manager.isUSBLinkDown)
    .sheet(item: $activePanel, onDismiss: panelDidDismiss) { panel in
      panelSheet(for: panel)
    }
    .sheet(item: $screenshot) { captured in
      ScreenshotSheet(image: captured.image, deviceName: session.device.name)
        .presentationDetents([.medium, .large])
        .tint(theme.controlTint(for: effectivePanelScheme))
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
      UIApplication.shared.isIdleTimerDisabled = true
      session.connect()
    }
    .onDisappear {
      UIApplication.shared.isIdleTimerDisabled = false
      AppDelegate.orientationLock = .all
      collapseTask?.cancel()
      session.disconnect()
    }
    .onChange(of: session.manager.connectionState) { _, state in
      session.handleConnectionStateChange()
      if state == .connected {
        scheduleCollapse()
        offerGestureGuideOnce()
      } else if barState == .collapsed {
        // Connection trouble deserves the full bar, with its status.
        barState = .expanded
      }
    }
    .onChange(of: session.manager.latencyMs) { _, _ in
      session.updateLiveActivity()
    }
    .onChange(of: session.manager.videoState) { _, _ in
      session.handleVideoStateChange()
    }
    .onChange(of: session.manager.diagnostics) { _, diagnostics in
      session.performance.record(diagnostics)
      session.handleStatsUpdate()
    }
    .onChange(of: scenePhase) { _, phase in
      switch phase {
      case .active: session.handleReturnToForeground()
      case .background: session.handleEnterBackground()
      case .inactive: break
      @unknown default: break
      }
    }
    .onChange(of: session.preferences.isObserveOnly) { _, observing in
      session.toasts.show(
        observing ? "Observe mode" : "Control mode",
        detail: observing ? "View only; nothing is sent to the computer" : "Touches and keys reach the computer",
        systemImage: observing ? "eye" : "cursorarrow.motionlines"
      )
    }
    .onChange(of: session.preferences.pointerMode) { _, mode in
      session.toasts.show(
        mode == .direct ? "Switched to Direct Touch" : "Switched to Trackpad",
        systemImage: mode.systemImage
      )
    }
    .onChange(of: session.preferences.followsCursor) { _, following in
      session.toasts.show(
        following ? "Follow Cursor on" : "Follow Cursor off",
        detail: following
          ? (session.preferences.pointerMode == .direct
            ? "Hold a finger near an edge to pan"
            : "The picture pans to keep the cursor in view")
          : nil,
        systemImage: following ? "scope" : "viewfinder"
      )
    }
    .onChange(of: session.preferences.fitMode) { _, mode in
      session.toasts.show(mode.title, systemImage: mode.systemImage, duration: .seconds(1.2))
    }
    .onChange(of: isPanZoomMode) { _, panning in
      session.toasts.show(
        panning ? "Pan & Zoom" : "Pointer Control",
        detail: panning ? "Drag moves the picture; double-tap resets" : nil,
        systemImage: panning ? "hand.draw.fill" : "cursorarrow",
        duration: .seconds(1.6)
      )
    }
    .onChange(of: gameController.isVirtualGamepadVisible) { _, visible in
      // The gamepad fills the lower part of the screen, so the bar moves up
      // and folds away while it's out.
      if visible {
        barEdge = .top
        barState = .collapsed
      }
    }
    .sensoryFeedback(.impact(weight: .light), trigger: barState)
    .sensoryFeedback(.impact(flexibility: .rigid), trigger: screenshot?.id) { _, captured in captured != nil }
    .sensoryFeedback(.selection, trigger: barEdge)
  }

  /// The rotation the controls are drawn with: the picture's, when they follow it.
  private var controlRotation: ScreenRotation {
    session.preferences.controlsFollowRotation ? session.preferences.rotation : .none
  }

  // MARK: - Screen

  @ViewBuilder
  private var screen: some View {
    if session.manager.videoTrack != nil {
      KVMVideoView(
        session: session,
        preferences: session.preferences,
        controller: screenController,
        isPanZoomMode: $isPanZoomMode,
        isGamepadActive: gameController.isVirtualGamepadVisible,
        tint: theme.controlTint(for: .dark),
        onInteraction: {},
        onToggleControls: toggleControls,
        onKeyboardVisibilityChange: { visible in
          withAnimation(.snappy) { isSoftKeyboardVisible = visible }
        },
        onOpenKeyPanel: {
          screenController.setKeyboardVisible(false)
          activePanel = .keyboard
        },
        controlRotation: controlRotation,
        onCursorBandChange: moveBarAway
      )
    } else {
      Color.black
    }
  }

  /// Explains a missing picture. Drawn with the controls, so it reads the right
  /// way up when they're turned.
  @ViewBuilder
  private var pictureProblem: some View {
    if session.manager.videoTrack != nil, let message = session.manager.videoState.errorMessage {
      // The stream is fine; the HDMI source itself has nothing to show.
      noSignalBadge(message)
    } else if session.isConnected && (session.manager.videoTrack == nil || videoVerdict != .healthy) {
      NoPictureOverlay(verdict: videoVerdict) { activePanel = .diagnostics }
    }
  }

  private func noSignalBadge(_ message: String) -> some View {
    VStack(spacing: 10) {
      Image(systemName: "display.trianglebadge.exclamationmark")
        .font(.system(size: 32))
        .symbolEffect(.pulse)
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

  // MARK: - Overlays

  /// Everything drawn over the picture, laid out in the controls' own rotation.
  @ViewBuilder
  private func overlays(size: CGSize, insets: EdgeInsets) -> some View {
    let isLandscape = size.width > size.height

    ZStack {
      pictureProblem

      if session.manager.connectionState != .connected {
        // Once there is a picture, a blip in the connection shouldn't black the
        // whole screen out — say so in a banner and leave the last frame visible.
        if session.manager.renderedFrameCount > 0, session.manager.passwordPrompt == nil {
          reconnectingBanner(insets: insets)
            .transition(.move(edge: .top).combined(with: .opacity))
        } else {
          statusOverlay(insets: insets)
            .transition(.opacity)
        }
      }

      if session.preferences.showsPerformanceOverlay && session.isConnected {
        performanceOverlay(insets: insets)
          .transition(.move(edge: .leading).combined(with: .opacity))
      }

      if session.isConnected, let usbState = session.manager.usbState, session.manager.isUSBLinkDown {
        usbLinkBanner(state: usbState, insets: insets)
          .transition(.move(edge: .top).combined(with: .opacity))
      }

      if gameController.isVirtualGamepadVisible {
        XboxControllerOverlay(session: session, isLandscape: isLandscape, screenSize: size)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }

      controlBar(insets: insets)

      toastLayer(insets: insets)
    }
    .frame(width: size.width, height: size.height)
  }

  private func controlBar(insets: EdgeInsets) -> some View {
    VStack(spacing: 0) {
      if barEdge == .bottom { Spacer(minLength: 0) }
      SessionControlBar(
        session: session,
        screenController: screenController,
        state: barState,
        edge: barEdge,
        isSoftKeyboardVisible: isSoftKeyboardVisible,
        isGamepadVisible: gameController.isVirtualGamepadVisible,
        orientationLock: orientationLock,
        isPanZoomMode: $isPanZoomMode,
        onAction: handle
      )
      .padding(.horizontal, 8)
      if barEdge == .top { Spacer(minLength: 0) }
    }
    .frame(maxWidth: .infinity, alignment: gameController.isVirtualGamepadVisible ? .leading : .center)
    .padding(.top, max(insets.top, 8) + 4)
    .padding(.bottom, max(insets.bottom, 8) + 4)
    .padding(.leading, insets.leading)
    .padding(.trailing, insets.trailing)
  }

  /// How far the top of the controls is taken up, so toasts sit below the bar.
  private func topClearance(insets: EdgeInsets) -> CGFloat {
    let base = max(insets.top, 8) + 6
    guard barEdge == .top else { return base }
    switch barState {
    case .expanded: return base + 54
    case .collapsed: return base + 38
    case .hidden: return base
    }
  }

  private func toastLayer(insets: EdgeInsets) -> some View {
    VStack {
      if let toast = session.toasts.current {
        SessionToastView(toast: toast) { session.toasts.dismiss() }
          .tint(theme.controlTint(for: .dark))
          .id(toast.id)
          .transition(
            .asymmetric(
              insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.85, anchor: .top)),
              removal: .opacity.combined(with: .scale(scale: 0.92, anchor: .top))
            )
          )
          .padding(.top, topClearance(insets: insets))
          .padding(.horizontal, 24)
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity)
  }

  private func usbLinkBanner(state: String, insets: EdgeInsets) -> some View {
    VStack {
      USBLinkBanner(state: state) {
        do {
          try await session.manager.reconnectUSB()
          session.toasts.show("USB reconnected", detail: "The computer is setting it up again", systemImage: "cable.connector", style: .success)
          return true
        } catch {
          session.toasts.show("Couldn't reconnect USB", detail: error.localizedDescription, systemImage: "cable.connector.slash", style: .failure)
          return false
        }
      }
      .padding(.top, topClearance(insets: insets) + 52)
      .padding(.horizontal, 16)
      Spacer(minLength: 0)
    }
  }

  private func performanceOverlay(insets: EdgeInsets) -> some View {
    VStack {
      HStack {
        PerformanceOverlayView(manager: session.manager, performance: session.performance)
        Spacer(minLength: 0)
      }
      .padding(.leading, insets.leading + 14)
      .padding(.top, topClearance(insets: insets) + 50)
      Spacer(minLength: 0)
    }
  }

  // MARK: - Control bar actions

  private func handle(_ action: SessionControlAction) {
    if activePanel != nil, action.needsPanelClosed {
      actionAfterDismiss = action
      activePanel = nil
      return
    }
    switch action {
    case .close:
      if session.isConnected { showDisconnectAlert = true } else { leave() }
    case .toggleKeyboard:
      screenController.setKeyboardVisible(!isSoftKeyboardVisible)
    case .toggleGamepad:
      withAnimation(.bouncy) {
        gameController.toggleVirtualGamepad(manager: session.manager)
      }
    case .openPanel(let panel):
      screenController.setKeyboardVisible(false)
      activePanel = panel
    case .screenshot:
      takeScreenshot()
    case .setOrientationLock(let lock):
      applyOrientationLock(lock)
    case .collapse:
      barState = .collapsed
    case .expand:
      barState = .expanded
    case .hide:
      hideControls()
    case .interacted:
      break
    case .menuOpened:
      isBarMenuOpen = true
      collapseTask?.cancel()
    case .menuClosed:
      isBarMenuOpen = false
    }
    if action.keepsBarOpen { scheduleCollapse() }
  }

  private func panelDidDismiss() {
    if let action = actionAfterDismiss {
      actionAfterDismiss = nil
      handle(action)
    }
    scheduleCollapse()
  }

  private var orientationLockBinding: Binding<OrientationLock> {
    Binding(get: { orientationLock }, set: { applyOrientationLock($0) })
  }

  /// Moves the bar to the opposite edge when the cursor reaches the edge it's on.
  private func moveBarAway(from band: CursorBand) {
    guard barState != .hidden, !gameController.isVirtualGamepadVisible else { return }
    switch (band, barEdge) {
    case (.bottom, .bottom): barEdge = .top
    case (.top, .top): barEdge = .bottom
    default: break
    }
  }

  /// Two-finger double-tap: hide everything for an unobstructed screen, or bring
  /// the bar back.
  private func toggleControls() {
    if barState == .hidden {
      barState = .expanded
      scheduleCollapse()
    } else {
      hideControls()
    }
  }

  private func hideControls() {
    collapseTask?.cancel()
    barState = .hidden
    session.toasts.show(
      "Controls hidden",
      detail: "Double-tap with two fingers to show them",
      systemImage: "eye.slash",
      duration: .seconds(2.6)
    )
  }

  /// Folds the expanded bar to its handle after a while without use, as long as
  /// nothing is open that it's needed for.
  private func scheduleCollapse() {
    collapseTask?.cancel()
    collapseTask = Task {
      try? await Task.sleep(for: Self.autoCollapseDelay)
      guard !Task.isCancelled else { return }
      await MainActor.run {
        guard barState == .expanded, activePanel == nil, !isBarMenuOpen, session.isConnected else { return }
        barState = .collapsed
      }
    }
  }

  private func applyOrientationLock(_ lock: OrientationLock) {
    orientationLock = lock
    guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
    AppDelegate.orientationLock = lock.mask
    windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: lock.mask)) { _ in }
    windowScene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    session.toasts.show(lock.title, systemImage: lock.systemImage, duration: .seconds(1.4))
  }

  // MARK: - Status

  private func statusOverlay(insets: EdgeInsets) -> some View {
    ZStack {
      ThemeBackdrop(theme: theme, colorScheme: .dark, intensity: 1.1)
        .opacity(0.97)

      VStack(spacing: 22) {
        if let prompt = session.manager.passwordPrompt, showsSignIn {
          SessionLoginView(
            device: session.device,
            prompt: prompt,
            rejections: session.manager.passwordRejections,
            isSigningIn: session.manager.connectionState == .authenticating,
            theme: theme,
            onSignIn: { password, remember in
              session.manager.signIn(password: password, remember: remember)
            },
            onCancel: { leave() }
          )
          .transition(.scale(scale: 0.94).combined(with: .opacity))
        } else {
          statusContent
        }
      }
      .animation(.spring(duration: 0.45, bounce: 0.2), value: session.manager.passwordPrompt)
      .padding(28)
      .padding(insets)
    }
  }

  /// The sign-in screen stays up while a password is being tried, so the
  /// card doesn't flicker away and back if it's wrong.
  private var showsSignIn: Bool {
    switch session.manager.connectionState {
    case .failed, .authenticating, .idle: return true
    case .connecting, .connected, .disconnected: return false
    }
  }

  @ViewBuilder
  private var statusContent: some View {
    Group {
        switch session.manager.connectionState {
        case .authenticating, .connecting, .idle:
          connectingIndicator
            .transition(.scale(scale: 0.92).combined(with: .opacity))
        case .failed(let message):
          statusCard(
            icon: "exclamationmark.triangle.fill",
            tint: .red,
            title: session.isReconnecting ? "Reconnecting…" : "Can't connect",
            message: message,
            primary: ("Try Again", { session.reconnect() }),
            secondary: cloudSignInAction
          )
          .transition(.scale(scale: 0.92).combined(with: .opacity))
        case .disconnected:
          statusCard(
            icon: "wifi.slash",
            tint: .orange,
            title: session.isReconnecting ? "Reconnecting…" : "Disconnected",
            message: "The connection to \(session.device.name) dropped.",
            primary: ("Reconnect", { session.reconnect() })
          )
          .transition(.scale(scale: 0.92).combined(with: .opacity))
        case .connected:
          EmptyView()
        }
    }
  }

  private var connectingIndicator: some View {
    VStack(spacing: 20) {
      let stage = ConnectionStage(session.manager.connectionState)
      ConnectionAnimationView(device: session.device, stage: stage, theme: theme)
        .padding(.bottom, 4)

      Text(session.device.name)
        .font(.title3.weight(.semibold))
        .foregroundStyle(.white)

      HStack(spacing: 8) {
        CircleDashedIcon()
          .frame(width: 14, height: 14)
        Label(
          session.isReconnecting ? session.statusMessage : "\(stage.title)…",
          systemImage: session.device.connectionType.systemImage
        )
        .contentTransition(.numericText())
      }
      .font(.caption)
      .foregroundStyle(theme.controlTint(for: .dark))
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .background(theme.accent.opacity(0.15), in: Capsule())
      .animation(.snappy, value: session.statusMessage)

      Button("Cancel") { leave() }
        .font(.subheadline)
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.7))
        .padding(.top, 6)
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
          .symbolEffect(.bounce, options: .nonRepeating, value: title)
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
        case .gestureGuide: GestureGuideView(preferences: session.preferences)
        case .display:
          DisplayOptionsView(
            session: session,
            screenController: screenController,
            isPanZoomMode: $isPanZoomMode,
            orientationLock: orientationLockBinding
          )
        case .options: SessionOptionsView(session: session, onAction: handle)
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
    // Keep the remote screen usable behind the keyboard panel, and visible behind
    // the display options so zoom and rotation can be seen as they change. The
    // detent named here has to be one of the detents offered above.
    .presentationBackgroundInteraction(backgroundInteraction(for: panel))
    .presentationContentInteraction(.scrolls)
    .presentationDragIndicator(.visible)
    .preferredColorScheme(colorMode.colorScheme)
    .tint(theme.controlTint(for: effectivePanelScheme))
  }

  private func backgroundInteraction(for panel: SessionPanel) -> PresentationBackgroundInteraction {
    switch panel {
    case .keyboard: return .enabled(upThrough: .height(300))
    case .display: return .enabled(upThrough: .medium)
    default: return .automatic
    }
  }

  // MARK: - Helpers

  private func reconnectingBanner(insets: EdgeInsets) -> some View {
    VStack {
      HStack(spacing: 8) {
        CircleDashedIcon()
          .frame(width: 14, height: 14)
          .foregroundStyle(.white)
        Text(session.statusMessage)
          .font(.footnote.weight(.medium).monospacedDigit())
          .foregroundStyle(.white)
          .contentTransition(.numericText())
        Button("Retry") { session.reconnect() }
          .font(.footnote.weight(.semibold))
          .buttonStyle(.plain)
          .foregroundStyle(theme.controlTint(for: .dark))
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 9)
      .floatingGlass(in: Capsule())
      .environment(\.colorScheme, .dark)
      .padding(.top, topClearance(insets: insets) + 50)
      .animation(.snappy, value: session.statusMessage)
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

  private var takenOverBinding: Binding<Bool> {
    Binding(
      get: { session.manager.wasTakenOver },
      set: { isPresented in
        if !isPresented { session.manager.acknowledgeTakeover() }
      }
    )
  }

  private func takeScreenshot() {
    guard let image = session.snapshots.makeImage() else {
      session.toasts.show("No picture to capture", detail: "Wait for the video to start", systemImage: "camera.viewfinder", style: .warning)
      return
    }
    screenshot = CapturedScreenshot(image: image)
  }

  /// Shows the gesture guide the first time any session connects, so the
  /// gestures beyond tap and drag are discoverable.
  private func offerGestureGuideOnce() {
    guard !hasSeenGestureGuide else { return }
    hasSeenGestureGuide = true
    Task {
      try? await Task.sleep(for: .seconds(1.2))
      await MainActor.run {
        if activePanel == nil { activePanel = .gestureGuide }
      }
    }
  }

  private func leave() {
    UIApplication.shared.isIdleTimerDisabled = false
    AppDelegate.orientationLock = .all
    session.disconnect()
    dismiss()
  }
}

private extension SessionControlAction {
  /// Actions that can't run while a sheet is up, so a sheet closes first.
  var needsPanelClosed: Bool {
    switch self {
    case .screenshot, .hide, .toggleKeyboard, .toggleGamepad, .close: return true
    default: return false
    }
  }

  /// Whether this action counts as using the bar, restarting its idle timer.
  var keepsBarOpen: Bool {
    switch self {
    case .collapse, .hide, .close, .openPanel, .screenshot, .menuOpened: return false
    default: return true
    }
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
