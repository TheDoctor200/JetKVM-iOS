import SwiftUI
import WebRTC

enum SessionPanel: String, Identifiable {
  case keyboard, power, settings, terminal
  var id: String { rawValue }
}

struct KVMSessionView: View {
  @State var session: KVMSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.theme) private var theme
  @State private var activePanel: SessionPanel?
  @State private var showHint = true
  @State private var currentButtons: HIDService.MouseButton = []
  @State private var showDisconnectAlert = false
  @State private var controlsVisible = true
  @State private var hideControlsTask: Task<Void, Never>?

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()

      VStack(spacing: 0) {
        // Video area
        Group {
          if session.manager.videoTrack != nil {
            KVMVideoView(session: session, currentButtons: $currentButtons)
          } else {
            connectionPlaceholder
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .onTapGesture {
          withAnimation(.snappy) { showHint = false }
          scheduleHideControls()
        }

        // Bottom slide-up panel
        if let panel = activePanel {
          VStack(spacing: 0) {
            // Drag handle
            Capsule()
              .fill(.secondary.opacity(0.4))
              .frame(width: 36, height: 4)
              .padding(.top, 8)
              .padding(.bottom, 4)
            panelView(for: panel)
              .frame(maxHeight: panelHeight(for: panel))
          }
          .background(.ultraThickMaterial)
          .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }

      // Overlays
      if shouldShowOverlay { connectionOverlay }

      // Top HUD bar (auto-hides)
      if controlsVisible || !session.isConnected {
        VStack {
          hudBar
            .transition(.move(edge: .top).combined(with: .opacity))
          Spacer()
          if session.isConnected {
            bottomControls
              .transition(.move(edge: .bottom).combined(with: .opacity))
          }
        }
        .ignoresSafeArea(edges: .bottom)
      }

      // Touch hint
      if showHint && session.isConnected {
        hintOverlay
          .onAppear {
            Task {
              try? await Task.sleep(nanoseconds: 3_500_000_000)
              withAnimation { showHint = false }
            }
          }
      }
    }
    .ignoresSafeArea(.keyboard)
    .navigationBarHidden(true)
    .alert("Disconnect?", isPresented: $showDisconnectAlert) {
      Button("Cancel", role: .cancel) {}
      Button("Disconnect", role: .destructive) { disconnect() }
    } message: {
      Text("Your active KVM session will end.")
    }
    .task { session.connect() }
    .onDisappear { session.disconnect() }
    .onAppear { scheduleHideControls() }
  }

  // MARK: - HUD Bar

  private var hudBar: some View {
    HStack(spacing: 12) {
      // Back / disconnect
      Button {
        if session.isConnected { showDisconnectAlert = true } else { disconnect() }
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 32, height: 32)
          .background(.white.opacity(0.2), in: Circle())
      }
      .accessibilityLabel("Disconnect")

      // Device name + status
      VStack(alignment: .leading, spacing: 2) {
        Text(session.device.name)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.white)
          .lineLimit(1)
        HStack(spacing: 5) {
          Circle()
            .fill(statusColor)
            .frame(width: 6, height: 6)
          Text(statusLabel)
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.75))
          if session.isConnected && session.manager.latencyMs > 0 {
            Text("·")
              .foregroundStyle(.white.opacity(0.4))
            Text("\(session.manager.latencyMs) ms")
              .font(.caption2)
              .foregroundStyle(.white.opacity(0.75))
          }
          // Connection type
          Label(session.device.connectionType.displayName,
                systemImage: session.device.connectionType.systemImage)
            .font(.caption2)
            .foregroundStyle(theme.accent.opacity(0.9))
            .labelStyle(.iconOnly)
        }
      }

      Spacer()

      // Keyboard toggle
      toolbarButton(
        icon: "keyboard",
        label: "Keyboard",
        active: activePanel == .keyboard
      ) {
        withAnimation(.snappy) { activePanel = activePanel == .keyboard ? nil : .keyboard }
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .padding(.top, 44) // safe area
    .background(
      LinearGradient(
        colors: [.black.opacity(0.7), .clear],
        startPoint: .top,
        endPoint: .bottom
      )
    )
  }

  // MARK: - Bottom Controls

  private var bottomControls: some View {
    HStack(spacing: 16) {
      Spacer()

      toolbarButton(icon: "bolt.circle", label: "Power Control", active: activePanel == .power) {
        withAnimation(.snappy) { activePanel = activePanel == .power ? nil : .power }
      }

      toolbarButton(icon: "terminal", label: "Terminal", active: activePanel == .terminal) {
        withAnimation(.snappy) { activePanel = activePanel == .terminal ? nil : .terminal }
      }

      toolbarButton(icon: "gear", label: "Settings", active: activePanel == .settings) {
        withAnimation(.snappy) { activePanel = activePanel == .settings ? nil : .settings }
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
    .padding(.bottom, 20)
    .background(
      LinearGradient(
        colors: [.clear, .black.opacity(0.6)],
        startPoint: .top,
        endPoint: .bottom
      )
    )
  }

  private func toolbarButton(icon: String, label: String, active: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon)
        .font(.system(size: 18, weight: .medium))
        .foregroundStyle(active ? theme.accent : .white.opacity(0.85))
        .frame(width: 44, height: 44)
        .background(
          Circle().fill(active ? theme.accent.opacity(0.2) : .white.opacity(0.1))
        )
        .overlay(
          Circle().stroke(active ? theme.accent.opacity(0.5) : .clear, lineWidth: 1)
        )
    }
    .accessibilityLabel(label)
  }

  // MARK: - Connection Placeholder

  private var connectionPlaceholder: some View {
    ZStack {
      LinearGradient(
        colors: theme.darkGradient,
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )

      VStack(spacing: 24) {
        Image("JetKVMDevice")
          .resizable()
          .scaledToFit()
          .frame(maxWidth: 260)
          .opacity(0.5)
          .blur(radius: 1)
          .shadow(color: theme.accent.opacity(0.3), radius: 20)

        VStack(spacing: 8) {
          Image("JetKVMLogo")
            .resizable()
            .scaledToFit()
            .frame(height: 20)
            .colorMultiply(.white)
            .opacity(0.6)

          Text(placeholderMessage)
            .foregroundStyle(.white.opacity(0.5))
            .font(.caption)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  // MARK: - Connection Overlay

  private var connectionOverlay: some View {
    ZStack {
      Color.black.opacity(0.75)
        .ignoresSafeArea()

      VStack(spacing: 24) {
        switch session.manager.connectionState {
        case .connecting:
          connectingIndicator

        case .failed(let msg):
          VStack(spacing: 16) {
            ZStack {
              Circle()
                .fill(.red.opacity(0.15))
                .frame(width: 80, height: 80)
              Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 36))
                .foregroundStyle(.red)
            }
            Text("Connection Failed")
              .font(.title3.weight(.bold))
              .foregroundStyle(.white)
            Text(msg)
              .font(.subheadline)
              .foregroundStyle(.white.opacity(0.7))
              .multilineTextAlignment(.center)
              .padding(.horizontal, 32)
            Button("Retry") {
              session.disconnect()
              session.connect()
            }
            .buttonStyle(.borderedProminent)
            .tint(theme.accent)
          }

        case .disconnected:
          VStack(spacing: 16) {
            ZStack {
              Circle()
                .fill(.orange.opacity(0.15))
                .frame(width: 80, height: 80)
              Image(systemName: "wifi.slash")
                .font(.system(size: 36))
                .foregroundStyle(.orange)
            }
            Text("Disconnected")
              .font(.title3.weight(.bold))
              .foregroundStyle(.white)
            Button("Reconnect") {
              session.disconnect()
              session.connect()
            }
            .buttonStyle(.borderedProminent)
            .tint(theme.accent)
          }

        default:
          EmptyView()
        }
      }
    }
  }

  private var connectingIndicator: some View {
    VStack(spacing: 24) {
      ZStack {
        // Pulsing rings
        ForEach(0..<3, id: \.self) { i in
          Circle()
            .stroke(theme.accent.opacity(0.25 - Double(i) * 0.06), lineWidth: 1)
            .frame(width: CGFloat(100 + i * 40), height: CGFloat(100 + i * 40))
        }

        // Device image in circle
        Image("JetKVMDevice")
          .resizable()
          .scaledToFill()
          .frame(width: 80, height: 80)
          .clipShape(Circle())
          .overlay(Circle().stroke(theme.accent.opacity(0.4), lineWidth: 2))
          .shadow(color: theme.accent.opacity(0.4), radius: 20)
      }
      .frame(height: 200)

      VStack(spacing: 8) {
        // JetKVM logo
        Image("JetKVMLogo")
          .resizable()
          .scaledToFit()
          .frame(height: 20)
          .colorMultiply(.white)
          .opacity(0.9)

        Text(session.device.name)
          .font(.title3.weight(.bold))
          .foregroundStyle(.white)

        HStack(spacing: 6) {
          Image(systemName: session.device.connectionType.systemImage)
            .font(.caption)
          Text(session.device.connectionType.displayName)
            .font(.caption)
        }
        .foregroundStyle(theme.accent)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(theme.accent.opacity(0.15), in: Capsule())
      }

      ProgressView()
        .tint(theme.accent)
        .scaleEffect(1.2)
    }
  }

  // MARK: - Hint Overlay

  private var hintOverlay: some View {
    VStack {
      Spacer()
      HStack(spacing: 0) {
        hintChip(icon: "hand.tap", text: "Tap\nleft click")
        Divider().frame(height: 30).padding(.horizontal, 8)
        hintChip(icon: "hand.tap.fill", text: "2-finger\nright click")
        Divider().frame(height: 30).padding(.horizontal, 8)
        hintChip(icon: "arrow.up.and.down.and.arrow.left.and.right", text: "Drag\nmove mouse")
        Divider().frame(height: 30).padding(.horizontal, 8)
        hintChip(icon: "hand.draw", text: "2-finger drag\nscroll")
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 14)
      .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
      .overlay(
        RoundedRectangle(cornerRadius: 18)
          .stroke(.white.opacity(0.12), lineWidth: 1)
      )
      .padding(.horizontal, 20)
      .padding(.bottom, 120)
    }
    .transition(.move(edge: .bottom).combined(with: .opacity))
  }

  private func hintChip(icon: String, text: String) -> some View {
    VStack(spacing: 5) {
      Image(systemName: icon)
        .font(.system(size: 16))
        .foregroundStyle(theme.accent)
      Text(text)
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.7))
        .multilineTextAlignment(.center)
        .lineSpacing(1)
    }
    .frame(maxWidth: .infinity)
  }

  // MARK: - Panel Views

  @ViewBuilder
  private func panelView(for panel: SessionPanel) -> some View {
    switch panel {
    case .keyboard:
      KeyboardPanelView(session: session)
    case .power:
      NavigationStack {
        PowerControlView(session: session)
      }
    case .settings:
      NavigationStack {
        DeviceSettingsView(session: session)
      }
    case .terminal:
      TerminalView(session: session)
    }
  }

  // MARK: - Helpers

  private var shouldShowOverlay: Bool {
    switch session.manager.connectionState {
    case .connecting, .failed, .disconnected: return true
    case .connected, .idle: return false
    }
  }

  private var placeholderMessage: String {
    switch session.manager.connectionState {
    case .connecting: return "Establishing WebRTC connection…"
    case .connected: return "Waiting for video stream…"
    case .disconnected: return "Disconnected"
    case .failed(let msg): return msg
    case .idle: return ""
    }
  }

  private var statusColor: Color {
    switch session.manager.connectionState {
    case .connected: return .green
    case .connecting: return .yellow
    case .disconnected, .failed: return .red
    case .idle: return .gray
    }
  }

  private var statusLabel: String {
    switch session.manager.connectionState {
    case .connected: return "Connected"
    case .connecting: return "Connecting"
    case .disconnected: return "Disconnected"
    case .failed: return "Failed"
    case .idle: return "Idle"
    }
  }

  private func panelHeight(for panel: SessionPanel) -> CGFloat {
    switch panel {
    case .keyboard: return 270
    case .power, .settings: return 420
    case .terminal: return 320
    }
  }

  private func scheduleHideControls() {
    hideControlsTask?.cancel()
    withAnimation(.snappy) { controlsVisible = true }
    hideControlsTask = Task {
      try? await Task.sleep(nanoseconds: 4_000_000_000)
      guard !Task.isCancelled else { return }
      await MainActor.run {
        if activePanel == nil && session.isConnected {
          withAnimation(.easeOut(duration: 0.4)) { controlsVisible = false }
        }
      }
    }
  }

  private func disconnect() {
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
            .foregroundStyle(session.terminalOutput.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.green))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .id("end")
        }
        .background(Color.black)
        .onChange(of: session.terminalOutput) { _, _ in
          proxy.scrollTo("end", anchor: .bottom)
        }
      }

      Divider()

      HStack(spacing: 8) {
        Text("$")
          .foregroundStyle(.green)
          .font(.system(.body, design: .monospaced))
        TextField("Command…", text: $command)
          .autocorrectionDisabled()
          .autocapitalization(.none)
          .font(.system(.body, design: .monospaced))
          .onSubmit {
            session.manager.sendToTerminal(command + "\n")
            command = ""
          }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .background(.black)
    }
  }
}
