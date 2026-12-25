import SwiftUI

/// How much of the control bar is showing.
enum ControlBarState: Equatable {
  /// The full bar of controls.
  case expanded
  /// A small handle with the connection status; tap it to expand.
  case collapsed
  /// Nothing at all, for an unobstructed screen. A two-finger double-tap brings
  /// the bar back.
  case hidden
}

/// Something the control bar asks the session screen to do.
enum SessionControlAction {
  case close
  case toggleKeyboard
  case toggleGamepad
  case openPanel(SessionPanel)
  case screenshot
  case setOrientationLock(OrientationLock)
  case collapse
  case expand
  case hide
  /// Any use of the bar, which keeps it from collapsing out from under you.
  case interacted
  /// One of the bar's menus opened or closed. The bar stays expanded while a
  /// menu is showing, or the menu would vanish along with it.
  case menuOpened
  case menuClosed
}

/// A single floating bar with every session control, compact enough for a phone
/// held either way. It folds down to a handle when idle.
struct SessionControlBar: View {
  let session: KVMSession
  let screenController: KVMScreenController
  let state: ControlBarState
  /// Which edge the bar is docked to, so the collapse chevron points the way the
  /// bar will go.
  let edge: VerticalEdge
  let isSoftKeyboardVisible: Bool
  let isGamepadVisible: Bool
  let orientationLock: OrientationLock
  @Binding var isPanZoomMode: Bool
  var onAction: (SessionControlAction) -> Void

  @Environment(\.theme) private var theme

  var body: some View {
    Group {
      switch state {
      case .expanded:
        ViewThatFits(in: .horizontal) {
          bar
          ScrollView(.horizontal) { bar }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
        .transition(.asymmetric(
          insertion: .scale(scale: 0.6, anchor: edge == .bottom ? .bottom : .top).combined(with: .opacity),
          removal: .scale(scale: 0.6, anchor: edge == .bottom ? .bottom : .top).combined(with: .opacity)
        ))
      case .collapsed:
        handle
          .transition(.scale(scale: 0.5).combined(with: .opacity))
      case .hidden:
        EmptyView()
      }
    }
    .environment(\.colorScheme, .dark)
    .tint(theme.controlTint(for: .dark))
    .animation(.bouncy(duration: 0.4), value: state)
  }

  // MARK: - Bar

  private var bar: some View {
    HStack(spacing: 2) {
      barButton("xmark", "End Session") { onAction(.close) }

      statusChip

      divider

      barToggle("keyboard", "Keyboard", isOn: isSoftKeyboardVisible) { onAction(.toggleKeyboard) }
      shortcutsMenu
      displayButton
      barToggle(isGamepadVisible ? "gamecontroller.fill" : "gamecontroller", "Gamepad", isOn: isGamepadVisible) {
        onAction(.toggleGamepad)
      }
      barButton("bolt.fill", "Power") { onAction(.openPanel(.power)) }
      moreButton
    }
    .padding(.horizontal, 6)
    .padding(.vertical, 5)
    .floatingGlass(in: Capsule())
    .fixedSize()
  }

  private var divider: some View {
    Capsule()
      .fill(.white.opacity(0.18))
      .frame(width: 1, height: 22)
      .padding(.horizontal, 3)
  }

  /// Connection status, which doubles as the collapse control: the chevron
  /// points the way the bar folds.
  private var statusChip: some View {
    Button {
      onAction(.collapse)
    } label: {
      HStack(spacing: 6) {
        SessionStatusDot(color: statusColor, isPulsing: !session.isConnected)
        Text(statusText)
          .font(.caption.weight(.semibold).monospacedDigit())
          .contentTransition(.numericText())
          .lineLimit(1)
        if session.preferences.isObserveOnly {
          Image(systemName: "eye.fill")
            .font(.caption2)
            .foregroundStyle(.orange)
        }
        performanceBadge
        Image(systemName: edge == .bottom ? "chevron.down" : "chevron.up")
          .font(.system(size: 9, weight: .bold))
          .foregroundStyle(.white.opacity(0.6))
      }
      .foregroundStyle(.white)
      .padding(.horizontal, 8)
      .frame(height: 38)
      .contentShape(Rectangle())
    }
    .buttonStyle(BarPressStyle())
    .animation(.snappy, value: statusText)
    .accessibilityLabel("Collapse Controls")
    .accessibilityValue(session.statusMessage)
  }

  /// A bolt while Ultra Performance runs; warning tint if it could not apply.
  @ViewBuilder
  private var performanceBadge: some View {
    switch session.performance.status {
    case .active(let quality, let link):
      Image(systemName: "bolt.horizontal.fill")
        .font(.caption2)
        .foregroundStyle(.tint)
        .symbolEffect(.pulse, options: .nonRepeating)
        .transition(.scale.combined(with: .opacity))
        .accessibilityLabel("Ultra Performance, \(link.title), \(Int((quality * 100).rounded())) percent")
    case .starting:
      Image(systemName: "bolt.horizontal")
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.6))
        .symbolEffect(.pulse)
        .accessibilityLabel("Starting Ultra Performance")
    case .unavailable:
      Image(systemName: "bolt.horizontal.fill")
        .font(.caption2)
        .foregroundStyle(.orange)
        .accessibilityLabel("Ultra Performance unavailable")
    case .standard:
      EmptyView()
    }
  }

  private var statusText: String {
    if session.isConnected {
      return session.manager.latencyMs > 0 ? "\(session.manager.latencyMs) ms" : "Live"
    }
    return session.isReconnecting ? "\(session.reconnectAttempt)/\(KVMSession.maxReconnectAttempts)" : "…"
  }

  private var statusColor: Color {
    switch session.manager.connectionState {
    case .connected: return session.preferences.isObserveOnly ? .orange : .green
    case .authenticating, .connecting: return .yellow
    case .disconnected, .failed: return .red
    case .idle: return .gray
    }
  }

  // MARK: - Handle

  private var handle: some View {
    Button {
      onAction(.expand)
    } label: {
      HStack(spacing: 7) {
        SessionStatusDot(color: statusColor, isPulsing: !session.isConnected)
        Image(systemName: edge == .bottom ? "chevron.up" : "chevron.down")
          .font(.system(size: 11, weight: .bold))
          .foregroundStyle(.white.opacity(0.85))
      }
      .padding(.horizontal, 14)
      .frame(height: 28)
      .floatingGlass(in: Capsule())
      .contentShape(Capsule())
    }
    .buttonStyle(BarPressStyle())
    .accessibilityLabel("Show Controls")
    .accessibilityValue(session.statusMessage)
  }

  // MARK: - Menus

  private var shortcutsMenu: some View {
    let shortcuts = session.preferences.hostPlatform.shortcuts
    return Menu {
      tracked {
        ForEach(RemoteShortcut.Group.allCases, id: \.self) { group in
          Section(group.rawValue) {
            ForEach(shortcuts.filter { $0.group == group }) { shortcut in
              Button(shortcut.title, systemImage: shortcut.systemImage) {
                session.send(shortcut)
                session.toasts.show(shortcut.title, systemImage: shortcut.systemImage, duration: .seconds(1.2))
              }
            }
          }
        }
      }
    } label: {
      barIcon("command")
    }
    .disabled(!session.canSendInput)
    .accessibilityLabel("\(session.preferences.hostPlatform.label) Shortcuts")
  }

  private var displayButton: some View {
    let preferences = session.preferences
    return Button {
      onAction(.openPanel(.display))
    } label: {
      barIcon(preferences.followsCursor ? "scope" : "display", isActive: preferences.followsCursor || isPanZoomMode)
    }
    .buttonStyle(BarPressStyle())
    .accessibilityLabel("Display")
  }

  private var moreButton: some View {
    Button {
      onAction(.openPanel(.options))
    } label: {
      barIcon("ellipsis")
    }
    .buttonStyle(BarPressStyle())
    .accessibilityLabel("More")
  }

  // MARK: - Building blocks

  /// Wraps a menu's contents so the bar hears when the menu opens and closes;
  /// a menu's items appear exactly while it's showing.
  private func tracked<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    Group { content() }
      .onAppear { onAction(.menuOpened) }
      .onDisappear { onAction(.menuClosed) }
  }

  private func barIcon(_ systemImage: String, isActive: Bool = false) -> some View {
    Image(systemName: systemImage)
      .font(.system(size: 17, weight: .medium))
      .contentTransition(.symbolEffect(.replace))
      .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.92)))
      .frame(width: 34, height: 38)
      .contentShape(Rectangle())
  }

  private func barButton(_ systemImage: String, _ label: String, action: @escaping () -> Void) -> some View {
    Button {
      action()
    } label: {
      barIcon(systemImage)
    }
    .buttonStyle(BarPressStyle())
    .accessibilityLabel(label)
  }

  private func barToggle(_ systemImage: String, _ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
    Button {
      action()
    } label: {
      barIcon(systemImage, isActive: isOn)
        .symbolEffect(.bounce, value: isOn)
        .background {
          if isOn {
            Circle()
              .fill(.tint.opacity(0.22))
              .frame(width: 32, height: 32)
              .transition(.scale.combined(with: .opacity))
          }
        }
        .animation(.bouncy, value: isOn)
    }
    .buttonStyle(BarPressStyle())
    .accessibilityLabel(label)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

/// The connection status dot, which breathes while the state is still settling.
struct SessionStatusDot: View {
  let color: Color
  let isPulsing: Bool

  var body: some View {
    Circle()
      .fill(color)
      .frame(width: 7, height: 7)
      .background {
        if isPulsing {
          Circle()
            .fill(color.opacity(0.5))
            .phaseAnimator([false, true]) { content, expanded in
              content
                .scaleEffect(expanded ? 2.4 : 1)
                .opacity(expanded ? 0 : 1)
            } animation: { expanded in
              expanded ? .easeOut(duration: 1.1) : .linear(duration: 0.01)
            }
        }
      }
      .animation(.smooth, value: color)
  }
}

/// Bar controls dip and dim slightly while pressed.
private struct BarPressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.86 : 1)
      .opacity(configuration.isPressed ? 0.75 : 1)
      .animation(.snappy(duration: 0.18), value: configuration.isPressed)
  }
}
