import SwiftUI

/// Live view of what the media connection is doing, so a black picture can be
/// traced to a cause instead of guessed at.
struct DiagnosticsView: View {
  let session: KVMSession
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme

  private var diagnostics: ConnectionDiagnostics { session.manager.diagnostics }

  private var verdict: ConnectionDiagnostics.Verdict {
    diagnostics.verdict(
      isConnected: session.isConnected,
      secondsSinceConnected: session.secondsSinceConnected,
      renderedFrames: session.manager.renderedFrameCount
    )
  }

  var body: some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: 8) {
          Label(verdict.title, systemImage: icon(for: verdict))
            .font(.headline)
            .foregroundStyle(tint(for: verdict))
          Text(verdict.detail)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section("Video stream") {
        row("Stream negotiated", diagnostics.hasInboundVideoStream ? "Yes" : "No")
        if let direction = diagnostics.negotiatedDirection {
          row("Device's answer", direction == "rejected" ? "Video rejected" : direction)
        }
        row("Codec", diagnostics.videoCodec ?? "—")
        row("Decoder", diagnostics.decoderImplementation ?? "—")
        row("Frames decoded", "\(diagnostics.framesDecoded)")
        row("Key frames", "\(diagnostics.keyFramesDecoded)")
        row("Frame rate", diagnostics.framesPerSecond > 0
          ? String(format: "%.0f fps", diagnostics.framesPerSecond) : "—")
        row("Frame size", diagnostics.resolutionLabel ?? "—")
        row("Frames rendered", "\(session.manager.renderedFrameCount)")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section("Transport") {
        row("Route", diagnostics.routeLabel ?? "—")
        row("Round trip", diagnostics.roundTripMs.map { "\($0) ms" } ?? "—")
        row("Data received", byteLabel(diagnostics.bytesReceived))
        row("Packets received", "\(diagnostics.packetsReceived)")
        row("Packets lost", "\(diagnostics.packetsLost)")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section("Device") {
        row("HDMI input", session.manager.videoState.errorMessage
          ?? session.manager.videoState.resolutionLabel)
        row("Input channel", session.manager.isHIDReady ? "Ready" : "Not ready")
        row("Connection", session.device.connectionType.displayName)
        if session.device.isCloud {
          row("Cloud", session.device.cloudProvider.name)
        }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section("Session log") {
        if session.manager.log.entries.isEmpty {
          Text("No events yet.")
            .foregroundStyle(.secondary)
        }
        ForEach(session.manager.log.entries.reversed()) { entry in
          HStack(alignment: .top, spacing: 8) {
            Image(systemName: entry.stage.systemImage)
              .foregroundStyle(entry.stage == .problem ? Color.red : Color.secondary)
              .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
              Text(entry.message)
                .font(.caption)
              Text(entry.label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
          }
        }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        Button("Reconnect", systemImage: "arrow.clockwise") {
          session.reconnect()
        }
        ShareLink("Copy log for support", item: session.manager.log.transcript)
      } footer: {
        Text("These figures come straight from WebRTC and refresh every couple of seconds.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))
    }
    .task { await session.manager.recordDeviceVideoStatus() }
  }

  private func row(_ title: String, _ value: String) -> some View {
    LabeledContent(title) {
      Text(value)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.trailing)
    }
  }

  private func byteLabel(_ bytes: Int64) -> String {
    guard bytes > 0 else { return "0" }
    return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .binary)
  }

  private func icon(for verdict: ConnectionDiagnostics.Verdict) -> String {
    switch verdict {
    case .healthy: return "checkmark.circle.fill"
    case .waiting: return "clock"
    case .notNegotiated: return "xmark.octagon.fill"
    case .noPackets: return "antenna.radiowaves.left.and.right.slash"
    case .notDecoding: return "exclamationmark.triangle.fill"
    case .notDrawing: return "rectangle.slash"
    }
  }

  private func tint(for verdict: ConnectionDiagnostics.Verdict) -> Color {
    switch verdict {
    case .healthy: return .green
    case .waiting: return .secondary
    case .notNegotiated, .noPackets: return .red
    case .notDecoding, .notDrawing: return .orange
    }
  }
}

/// Compact version shown over the video area while there is no picture.
struct NoPictureOverlay: View {
  let verdict: ConnectionDiagnostics.Verdict
  let onOpenDiagnostics: () -> Void

  var body: some View {
    VStack(spacing: 14) {
      Image(systemName: verdict == .waiting ? "hourglass" : "display.trianglebadge.exclamationmark")
        .font(.system(size: 34))
        .foregroundStyle(.white.opacity(0.9))
      Text(verdict.title)
        .font(.headline)
        .foregroundStyle(.white)
      Text(verdict.detail)
        .font(.footnote)
        .foregroundStyle(.white.opacity(0.75))
        .multilineTextAlignment(.center)
        .frame(maxWidth: 320)
      if verdict != .waiting {
        Button("Show details", systemImage: "stethoscope", action: onOpenDiagnostics)
          .buttonStyle(.borderedProminent)
          .controlSize(.small)
      }
    }
    .padding(24)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    .padding(28)
  }
}
