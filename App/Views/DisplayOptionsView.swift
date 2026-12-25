import SwiftUI

/// Picture size, zoom, rotation, cursor following, orientation, and streaming
/// performance for the session, as a scrolling sheet. The remote screen stays
/// visible above it, so each change can be seen as it's made.
struct DisplayOptionsView: View {
  let session: KVMSession
  let screenController: KVMScreenController
  @Binding var isPanZoomMode: Bool
  @Binding var orientationLock: OrientationLock
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme

  private var tint: Color { theme.controlTint(for: colorScheme) }

  var body: some View {
    @Bindable var preferences = session.preferences

    Form {
      Section {
        Picker("Picture Size", selection: $preferences.fitMode) {
          ForEach(VideoFitMode.allCases) { mode in
            Text(mode.label).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        .listRowSeparator(.hidden)

        HStack(spacing: 10) {
          zoomButton("Zoom Out", systemImage: "minus.magnifyingglass") { screenController.zoomOut() }
          zoomButton("Reset", systemImage: "arrow.down.right.and.arrow.up.left") { screenController.resetZoom() }
          zoomButton("Zoom In", systemImage: "plus.magnifyingglass") { screenController.zoomIn() }
        }
        .buttonStyle(.borderless)
      } header: {
        Text("Picture")
      } footer: {
        Text(fitModeExplanation(preferences.fitMode))
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        Picker("Rotate Picture", selection: $preferences.rotation) {
          ForEach(ScreenRotation.allCases) { rotation in
            Text(rotation.label).tag(rotation)
          }
        }
        .pickerStyle(.segmented)
        .listRowSeparator(.hidden)

        Toggle(isOn: $preferences.controlsFollowRotation) {
          Label("Turn Controls with Picture", systemImage: "rotate.3d")
        }
      } header: {
        Text("Rotation")
      } footer: {
        Text("Turns only what this app shows, for a portrait monitor or a phone held sideways. Nothing changes on the computer.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        Toggle(isOn: $preferences.followsCursor) {
          Label("Follow Cursor", systemImage: "scope")
        }
        Toggle(isOn: $isPanZoomMode) {
          Label("Pan & Zoom Only", systemImage: "hand.draw")
        }
      } header: {
        Text("Movement")
      } footer: {
        Text(preferences.pointerMode == .direct
          ? "Follow Cursor zooms in and pans as you drag a finger to an edge. Pan & Zoom Only stops touches from reaching the computer while you look around."
          : "Follow Cursor zooms in and keeps the cursor in view as you move it. Pan & Zoom Only stops touches from reaching the computer while you look around.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        Picker("Device Orientation", selection: $orientationLock) {
          ForEach(OrientationLock.allCases) { lock in
            Text(lock.rawValue).tag(lock)
          }
        }
        .pickerStyle(.segmented)
      } header: {
        Text("This Device's Orientation")
      } footer: {
        Text("Lock this phone or iPad to landscape or portrait for the session.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        Picker("Performance", selection: performanceModeBinding) {
          ForEach(StreamPerformanceMode.allCases) { mode in
            Text(mode.shortTitle).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        .listRowSeparator(.hidden)

        performanceStatus
      } header: {
        Text("Streaming")
      } footer: {
        Text("Ultra keeps the picture sharp on low mobile data and Wi-Fi, adjusting quality every second to the connection.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))
    }
    .tint(tint)
    .animation(.snappy, value: session.performance.status)
  }

  @ViewBuilder
  private var performanceStatus: some View {
    switch session.performance.status {
    case .active(let quality, let link):
      LabeledContent {
        Text("\(Int((quality * 100).rounded()))%")
          .font(.body.weight(.semibold).monospacedDigit())
          .contentTransition(.numericText(value: quality))
      } label: {
        Label(link.title, systemImage: link.systemImage)
          .foregroundStyle(link.accentColor(default: tint))
      }
    case .starting:
      Label("Tuning for \(session.performance.linkCondition.title)…", systemImage: "hourglass")
        .foregroundStyle(.secondary)
    case .unavailable(let message):
      VStack(alignment: .leading, spacing: 8) {
        Label(message, systemImage: "exclamationmark.triangle.fill")
          .foregroundStyle(.orange)
        Button("Try Again", systemImage: "arrow.clockwise") { session.performance.retry() }
      }
    case .standard:
      Label("Using the device's own quality setting", systemImage: "gauge.with.dots.needle.33percent")
        .foregroundStyle(.secondary)
    }
  }

  private var performanceModeBinding: Binding<StreamPerformanceMode> {
    Binding(
      get: { session.performance.mode },
      set: { session.performance.setMode($0) }
    )
  }

  private func zoomButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 4) {
        Image(systemName: systemImage)
          .font(.system(size: 18, weight: .medium))
        Text(title)
          .font(.caption.weight(.medium))
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 8)
      .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      .contentShape(Rectangle())
    }
  }

  private func fitModeExplanation(_ mode: VideoFitMode) -> String {
    switch mode {
    case .fit: return "The whole screen is visible."
    case .fill: return "Fills this screen edge to edge; drag with two fingers to see the rest."
    case .actual: return "One computer pixel per screen pixel, for the sharpest text; drag with two fingers to look around."
    }
  }
}
