import SwiftUI

/// Everything in the control bar's More button, as a scrolling sheet: the other
/// panels, input settings, tools, and device pages.
struct SessionOptionsView: View {
  let session: KVMSession
  var onAction: (SessionControlAction) -> Void
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme

  private var tint: Color { theme.controlTint(for: colorScheme) }

  var body: some View {
    @Bindable var preferences = session.preferences

    Form {
      Section {
        row("Virtual Media", systemImage: "opticaldisc") { onAction(.openPanel(.virtualMedia)) }
        row("Macros", systemImage: "command.square") { onAction(.openPanel(.macros)) }
        row("Device Settings", systemImage: "gearshape") { onAction(.openPanel(.settings)) }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        Picker("Mode", selection: $preferences.isObserveOnly) {
          Text("Control").tag(false)
          Text("Observe").tag(true)
        }
        .pickerStyle(.segmented)
        .listRowSeparator(.hidden)

        Picker("Pointer", selection: $preferences.pointerMode) {
          ForEach(PointerMode.allCases) { mode in
            Text(mode == .direct ? "Direct Touch" : "Trackpad").tag(mode)
          }
        }
        .pickerStyle(.segmented)

        Picker(selection: $preferences.hostPlatform) {
          ForEach(HostPlatform.allCases) { platform in
            Label(platform.label, systemImage: platform.systemImage).tag(platform)
          }
        } label: {
          Label("Computer", systemImage: preferences.hostPlatform.systemImage)
        }
        .pickerStyle(.menu)

        LabeledContent {
          Text(session.manager.keyboardLayout.title)
        } label: {
          Label("Keyboard Layout", systemImage: "globe")
        }

        VStack(alignment: .leading, spacing: 6) {
          Label("Pointer & Scroll Speed", systemImage: "speedometer")
          Slider(value: $preferences.pointerSpeed, in: ViewerPreferences.pointerSpeedRange) {
            Text("Pointer & Scroll Speed")
          } minimumValueLabel: {
            Image(systemName: "tortoise")
              .accessibilityLabel("Slower")
          } maximumValueLabel: {
            Image(systemName: "hare")
              .accessibilityLabel("Faster")
          }
        }
      } header: {
        Text("Input")
      } footer: {
        Text("Observe shows the screen without sending any input. Computer picks the shortcut keys and gestures for that system. The keyboard layout comes from the JetKVM's own settings and is used for typed and pasted text.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        Toggle(isOn: $preferences.predictsTouches) {
          Label("Touch Prediction", systemImage: "wand.and.rays")
        }
        Toggle(isOn: $preferences.instantTrackpadClicks) {
          Label("Instant Trackpad Clicks", systemImage: "bolt")
        }
        .disabled(preferences.pointerMode != .trackpad)
      } header: {
        Text("Low Latency")
      } footer: {
        Text("Touch Prediction sends the pointer about a frame ahead of your finger. Instant Trackpad Clicks sends taps at once instead of waiting a moment to see if you'll tap, then drag; drag by touching and holding instead. Always on: the screen runs at its fastest refresh rate while you touch, and on a busy link only your newest pointer position is sent, so the pointer never trails behind a queue.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section("Tools") {
        row("Screenshot", systemImage: "camera.viewfinder") { onAction(.screenshot) }
        row("Type Clipboard", systemImage: "doc.on.clipboard") { session.typeClipboard() }
        row("All Keys", systemImage: "keyboard.badge.ellipsis") { onAction(.openPanel(.keyboard)) }
        Toggle(isOn: $preferences.showsPerformanceOverlay) {
          Label("Performance Overlay", systemImage: "gauge.with.dots.needle.67percent")
        }
        Toggle(isOn: $preferences.showsTouchFeedback) {
          Label("Touch Feedback", systemImage: "hand.tap")
        }
        row("Gesture Guide", systemImage: "hand.point.up.left") { onAction(.openPanel(.gestureGuide)) }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section("Device") {
        row("Connection Info", systemImage: "stethoscope") { onAction(.openPanel(.diagnostics)) }
        row("Network", systemImage: "point.3.connected.trianglepath.dotted") { onAction(.openPanel(.network)) }
        row("Serial Console", systemImage: "cable.connector") { onAction(.openPanel(.serial)) }
        row("Terminal", systemImage: "terminal") { onAction(.openPanel(.terminal)) }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        row("Hide Controls", systemImage: "eye.slash", showsChevron: false) { onAction(.hide) }
        row("Reconnect", systemImage: "arrow.clockwise", showsChevron: false) { session.reconnect() }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))
    }
    .tint(tint)
  }

  private func row(
    _ title: String,
    systemImage: String,
    showsChevron: Bool = true,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack {
        Label {
          Text(title).foregroundStyle(.primary)
        } icon: {
          Image(systemName: systemImage).foregroundStyle(tint)
        }
        Spacer()
        if showsChevron {
          Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
        }
      }
      .contentShape(Rectangle())
    }
  }
}
