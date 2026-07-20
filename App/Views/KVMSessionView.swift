import SwiftUI
import WebRTC

enum SessionPanel: String, Identifiable {
  case keyboard, power, settings, terminal
  var id: String { rawValue }
}

struct KVMSessionView: View {
  @State var session: KVMSession
  @Environment(\.dismiss) private var dismiss
  @State private var activePanel: SessionPanel?
  @State private var showHint = true
  @State private var currentButtons: HIDService.MouseButton = []
  @State private var terminalOutput = ""
  @State private var showDisconnectAlert = false

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()

      VStack(spacing: 0) {
        // Video area
        Group {
          if let _ = session.manager.videoTrack {
            KVMVideoView(session: session, currentButtons: $currentButtons)
          } else {
            connectionPlaceholder
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .onTapGesture { dismissHints() }

        // Bottom panel
        if let panel = activePanel {
          VStack(spacing: 0) {
            Divider()
            panelView(for: panel)
              .frame(maxHeight: panelHeight(for: panel))
          }
          .transition(.move(edge: .bottom))
        }
      }

      // Connection state overlay
      if shouldShowOverlay {
        connectionOverlay
      }

      // Hint overlay
      if showHint && session.isConnected {
        hintOverlay
          .transition(.opacity)
          .onAppear {
            Task {
              try? await Task.sleep(nanoseconds: 4_000_000_000)
              withAnimation { showHint = false }
            }
          }
      }
    }
    .ignoresSafeArea(.keyboard)
    .navigationTitle(session.device.name)
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden()
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button {
          if session.isConnected {
            showDisconnectAlert = true
          } else {
            disconnect()
          }
        } label: {
          Image(systemName: "xmark")
        }
        .accessibilityLabel("Disconnect")
      }

      ToolbarItemGroup(placement: .primaryAction) {
        // Connection indicator
        connectionStatusButton

        Button {
          withAnimation(.snappy) {
            activePanel = activePanel == .keyboard ? nil : .keyboard
          }
        } label: {
          Image(systemName: "keyboard")
        }
        .accessibilityLabel("Keyboard")
        .tint(activePanel == .keyboard ? .accentColor : nil)

        Menu {
          Button {
            withAnimation(.snappy) {
              activePanel = activePanel == .power ? nil : .power
            }
          } label: {
            Label("Power Control", systemImage: "power")
          }

          Button {
            withAnimation(.snappy) {
              activePanel = activePanel == .settings ? nil : .settings
            }
          } label: {
            Label("Device Settings", systemImage: "gear")
          }

          Button {
            withAnimation(.snappy) {
              activePanel = activePanel == .terminal ? nil : .terminal
            }
          } label: {
            Label("Terminal", systemImage: "terminal")
          }
        } label: {
          Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("More options")
      }
    }
    .alert("Disconnect?", isPresented: $showDisconnectAlert) {
      Button("Cancel", role: .cancel) {}
      Button("Disconnect", role: .destructive) { disconnect() }
    } message: {
      Text("Your KVM session will end.")
    }
    .task { session.connect() }
    .onDisappear { session.disconnect() }
  }

  // MARK: - Subviews

  private var connectionPlaceholder: some View {
    VStack(spacing: 16) {
      Image(systemName: "display")
        .font(.system(size: 64))
        .foregroundStyle(.white.opacity(0.3))
      Text(placeholderMessage)
        .foregroundStyle(.white.opacity(0.6))
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var connectionOverlay: some View {
    ZStack {
      Color.black.opacity(0.6)
      VStack(spacing: 20) {
        if case .connecting = session.manager.connectionState {
          ProgressView()
            .tint(.white)
            .scaleEffect(1.5)
          Text("Connecting to \(session.device.name)…")
            .foregroundStyle(.white)
        } else if case .failed(let msg) = session.manager.connectionState {
          Image(systemName: "exclamationmark.triangle.fill")
            .font(.system(size: 44))
            .foregroundStyle(.yellow)
          Text("Connection Failed")
            .font(.headline)
            .foregroundStyle(.white)
          Text(msg)
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.8))
            .multilineTextAlignment(.center)
            .padding(.horizontal)
          Button("Retry") {
            session.disconnect()
            session.connect()
          }
          .buttonStyle(.borderedProminent)
        } else if case .disconnected = session.manager.connectionState {
          Image(systemName: "wifi.slash")
            .font(.system(size: 44))
            .foregroundStyle(.white.opacity(0.7))
          Text("Disconnected")
            .foregroundStyle(.white)
          Button("Reconnect") {
            session.disconnect()
            session.connect()
          }
          .buttonStyle(.borderedProminent)
        }
      }
    }
    .ignoresSafeArea()
  }

  private var hintOverlay: some View {
    VStack {
      Spacer()
      HStack(spacing: 20) {
        hintItem(icon: "hand.tap", label: "Tap to click")
        hintItem(icon: "hand.tap.fill", label: "2-finger tap: right-click")
        hintItem(icon: "hand.draw", label: "Drag to move")
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
      .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
      .padding(.bottom, 20)
    }
    .padding(.horizontal)
  }

  private func hintItem(icon: String, label: String) -> some View {
    VStack(spacing: 4) {
      Image(systemName: icon)
        .foregroundStyle(.white)
      Text(label)
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.8))
        .multilineTextAlignment(.center)
    }
  }

  private var connectionStatusButton: some View {
    HStack(spacing: 4) {
      Circle()
        .fill(statusColor)
        .frame(width: 8, height: 8)
      if session.isConnected && session.manager.latencyMs > 0 {
        Text("\(session.manager.latencyMs)ms")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .accessibilityLabel("Connection: \(statusLabel)")
  }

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
    case .connecting: return "Establishing connection…"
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
    case .keyboard: return 260
    case .power, .settings: return 400
    case .terminal: return 300
    }
  }

  private func dismissHints() {
    withAnimation { showHint = false }
    activePanel = nil
  }

  private func disconnect() {
    session.disconnect()
    dismiss()
  }
}

struct TerminalView: View {
  let session: KVMSession
  @State private var command = ""
  @State private var history: [String] = []

  var body: some View {
    VStack(spacing: 0) {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            Text(session.terminalOutput)
              .font(.system(.caption, design: .monospaced))
              .foregroundStyle(.green)
              .textSelection(.enabled)
              .id("bottom")
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(8)
        }
        .background(Color.black)
        .onChange(of: session.terminalOutput) { _, _ in
          proxy.scrollTo("bottom")
        }
      }

      Divider()

      HStack {
        Text("$")
          .foregroundStyle(.green)
          .monospaced()
        TextField("Command…", text: $command)
          .autocorrectionDisabled()
          .autocapitalization(.none)
          .monospaced()
          .onSubmit {
            session.manager.sendToTerminal(command + "\n")
            history.append(command)
            command = ""
          }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .background(Color.black)
    }
  }
}
