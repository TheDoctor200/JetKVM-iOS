import SwiftUI

/// Live stream statistics floating over the remote screen. Compact by default;
/// tap to expand into the full set.
struct PerformanceOverlayView: View {
  let manager: WebRTCManager
  var performance: PerformanceController?
  @State private var isExpanded = false

  var body: some View {
    Button(action: toggleExpanded) {
      content(manager.diagnostics)
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Performance")
    .accessibilityHint(isExpanded ? "Collapses the details" : "Shows more details")
  }

  private func toggleExpanded() {
    withAnimation(.snappy) { isExpanded.toggle() }
  }

  private func content(_ diagnostics: ConnectionDiagnostics) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 10) {
        metric(fpsText(diagnostics.framesPerSecond), "fps", tint: fpsTint(diagnostics.framesPerSecond))
        metric(bitrateValue, bitrateUnit)
        metric(manager.latencyMs > 0 ? "\(manager.latencyMs)" : "—", "ms", tint: latencyTint)
        if performance?.status.isActive == true {
          Image(systemName: "bolt.horizontal.fill")
            .font(.caption2)
            .foregroundStyle(.tint)
        }
        if let route = diagnostics.shortRouteLabel {
          Text(route)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.white.opacity(0.14), in: Capsule())
        }
        Image(systemName: "chevron.down")
          .font(.caption2.weight(.bold))
          .rotationEffect(.degrees(isExpanded ? 180 : 0))
          .foregroundStyle(.white.opacity(0.6))
      }

      if isExpanded {
        VStack(alignment: .leading, spacing: 4) {
          detailRow("Resolution", diagnostics.resolutionLabel ?? "—")
          detailRow("Codec", [diagnostics.videoCodec, diagnostics.decoderImplementation]
            .compactMap { $0 }.joined(separator: " · ").nonEmpty ?? "—")
          detailRow("Round trip", diagnostics.roundTripMs.map { "\($0) ms" } ?? "—")
          detailRow("Packet loss", String(format: "%.1f%%", diagnostics.packetLossRatio * 100))
          detailRow("Frames", "\(diagnostics.framesDecoded) decoded · \(diagnostics.keyFramesDecoded) key")
          detailRow("Received", ByteCountFormatter.string(fromByteCount: diagnostics.bytesReceived, countStyle: .file))
          detailRow("Mode", modeLabel)
          detailRow("Device", thermalLabel)
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
      }
    }
    .font(.caption.monospacedDigit())
    .foregroundStyle(.white)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .floatingGlass(in: RoundedRectangle(cornerRadius: isExpanded ? 16 : 14, style: .continuous))
    .environment(\.colorScheme, .dark)
    .contentShape(Rectangle())
    .animation(.smooth, value: diagnostics.framesPerSecond)
  }

  private func metric(_ value: String, _ unit: String, tint: Color = .white) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 2) {
      Text(value)
        .font(.caption.weight(.semibold).monospacedDigit())
        .foregroundStyle(tint)
        .contentTransition(.numericText())
      Text(unit)
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.6))
    }
  }

  private func detailRow(_ title: String, _ value: String) -> some View {
    HStack {
      Text(title)
        .foregroundStyle(.white.opacity(0.6))
      Spacer(minLength: 16)
      Text(value)
        .lineLimit(1)
    }
    .font(.caption2.monospacedDigit())
    .frame(width: 230)
  }

  private func fpsText(_ fps: Double) -> String {
    fps > 0 ? String(Int(fps.rounded())) : "—"
  }

  private func fpsTint(_ fps: Double) -> Color {
    switch fps {
    case 24...: return .green
    case 10..<24: return .yellow
    case 0.5..<10: return .red
    default: return .white
    }
  }

  private var latencyTint: Color {
    switch manager.latencyMs {
    case 1..<60: return .green
    case 60..<150: return .yellow
    case 150...: return .red
    default: return .white
    }
  }

  private var bitrateValue: String {
    let kbps = manager.receiveBitrateKbps
    guard kbps > 0 else { return "—" }
    return kbps >= 1000 ? String(format: "%.1f", kbps / 1000) : String(Int(kbps))
  }

  private var bitrateUnit: String {
    manager.receiveBitrateKbps >= 1000 ? "Mbps" : "kbps"
  }

  private var maximumRefreshRate: Int {
    (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.maximumFramesPerSecond ?? 60
  }

  private var modeLabel: String {
    switch performance?.status {
    case .active(let quality, let link):
      let pct = Int((quality * 100).rounded())
      let hz = performance?.isBoosting == true ? " · \(maximumRefreshRate) Hz" : ""
      return "Ultra · \(link.shortLabel) \(pct)%\(hz)"
    case .starting: return "Ultra · starting"
    case .unavailable: return "Standard (Ultra unavailable)"
    case .standard, nil: return "Standard"
    }
  }

  private var thermalLabel: String {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: return "Normal temperature"
    case .fair: return "Warm"
    case .serious: return "Hot"
    case .critical: return "Overheating"
    @unknown default: return "—"
    }
  }
}

private extension String {
  var nonEmpty: String? { isEmpty ? nil : self }
}
