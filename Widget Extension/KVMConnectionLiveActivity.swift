import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The open session, live on the Lock Screen and in the Dynamic Island.
struct KVMConnectionLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: KVMConnectionAttributes.self) { context in
      LockScreenActivityView(attributes: context.attributes, state: context.state, isStale: context.isStale)
        // The card paints its own blue; the tint matches it at the edges and
        // wherever iOS shows the activity without the card's background.
        .activityBackgroundTint(WidgetStyle.brandDeep)
        .activitySystemActionForegroundColor(.white)
        .widgetURL(AppDeepLink.session(deviceID: context.attributes.deviceId).url)
    } dynamicIsland: { context in
      let state = context.state
      let phaseColor = WidgetStyle.color(for: state.phase)

      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          DeviceSymbolTile(symbol: context.attributes.deviceSymbol, size: 40)
            .overlay(alignment: .bottomTrailing) {
              StatusDot(color: phaseColor, size: 10)
                .overlay(Circle().strokeBorder(.black, lineWidth: 2))
                .offset(x: 3, y: 3)
            }
            .padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(alignment: .leading, spacing: 1) {
            Text(context.attributes.deviceName)
              .font(.subheadline.weight(.semibold))
              .lineLimit(1)
              .minimumScaleFactor(0.8)
            Label(context.attributes.connectionTypeName, systemImage: context.attributes.connectionSymbol)
              .font(.caption2)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        DynamicIslandExpandedRegion(.trailing) {
          ExpandedTrailingReadout(state: state)
            .padding(.trailing, 4)
        }
        DynamicIslandExpandedRegion(.bottom) {
          HStack(spacing: 8) {
            PhaseBadge(state: state, isStale: context.isStale)
            if state.phase == .paused {
              Text("Tap to resume")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            } else if let resolution = state.resolution, state.phase == .live {
              Text(resolution)
                .font(.caption2.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            if state.isUltra {
              UltraBadge()
            }
            Spacer(minLength: 4)
            SessionTimeText(state: state)
              .font(.caption.weight(.semibold).monospacedDigit())
              .foregroundStyle(.secondary)
              .multilineTextAlignment(.trailing)
              .frame(maxWidth: 64, alignment: .trailing)
            EndSessionButton(compact: true)
          }
          .padding(.horizontal, 4)
          .padding(.top, 6)
        }
      } compactLeading: {
        Image(systemName: context.attributes.deviceSymbol)
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(phaseColor)
          .accessibilityLabel(context.attributes.deviceName)
      } compactTrailing: {
        CompactTrailingReadout(state: state)
      } minimal: {
        ZStack {
          Circle()
            .strokeBorder(phaseColor.opacity(0.9), lineWidth: 2)
          Image(systemName: state.phase == .live ? context.attributes.deviceSymbol : state.phase.systemImage)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(phaseColor)
        }
        .accessibilityLabel("\(context.attributes.deviceName), \(state.phase.label)")
      }
      .widgetURL(AppDeepLink.session(deviceID: context.attributes.deviceId).url)
      .keylineTint(phaseColor)
    }
  }
}

// MARK: - Lock Screen

/// JetKVM blue with the session's device, a big running clock, and its live
/// readings. The whole card opens the session; the × ends it.
struct LockScreenActivityView: View {
  let attributes: KVMConnectionAttributes
  let state: KVMConnectionAttributes.ContentState
  var isStale = false

  private var phaseColor: Color { WidgetStyle.color(for: state.phase) }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        JetKVMWordmark()
        Spacer(minLength: 8)
        PhaseBadge(state: state, isStale: isStale, onBrand: true)
      }
      deviceRow
      switch state.phase {
      case .live:
        readings
      case .paused:
        pausedRow
      case .connecting, .reconnecting, .ended, .failed:
        statusLine
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 14)
    .background {
      LiveActivityBackdrop(glow: glowColor)
    }
    .environment(\.colorScheme, .dark)
  }

  /// Sky blue normally; the status's own colour when something needs a look.
  private var glowColor: Color {
    switch state.phase {
    case .failed: return WidgetStyle.offline
    case .paused: return WidgetStyle.attention
    default: return WidgetStyle.brandSky
    }
  }

  // MARK: Device and clock

  private var deviceRow: some View {
    HStack(spacing: 12) {
      Image(systemName: attributes.deviceSymbol)
        .font(.system(size: 19, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 42, height: 42)
        .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(.white.opacity(0.22), lineWidth: 0.5)
        }
        .overlay(alignment: .bottomTrailing) {
          StatusDot(color: phaseColor, size: 11, glows: !isStale)
            .overlay(Circle().strokeBorder(WidgetStyle.brandDeep, lineWidth: 2))
            .offset(x: 3, y: 3)
        }
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 2) {
        Text(attributes.deviceName)
          .font(.headline)
          .foregroundStyle(.white)
          .lineLimit(1)
        HStack(spacing: 4) {
          Image(systemName: attributes.connectionSymbol)
          Text(subtitle)
            .lineLimit(1)
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.72))
      }

      Spacer(minLength: 8)

      if state.connectedSince != nil {
        VStack(alignment: .trailing, spacing: 0) {
          SessionTimeText(state: state)
            .font(.system(.title2, design: .rounded).weight(.semibold).monospacedDigit())
            .foregroundStyle(.white)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 96, alignment: .trailing)
            .opacity(state.phase == .paused ? 0.75 : 1)
          Text("Session")
            .font(.caption2.weight(.semibold))
            .textCase(.uppercase)
            .foregroundStyle(.white.opacity(0.55))
        }
        .accessibilityElement(children: .combine)
      }
    }
  }

  private var subtitle: String {
    var parts = [attributes.connectionTypeName]
    if state.isObserveOnly { parts.append("View only") }
    return parts.joined(separator: " · ")
  }

  // MARK: Readings

  private var readings: some View {
    HStack(spacing: 6) {
      ReadingChip {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
          Text(state.latencyMs > 0 ? "\(state.latencyMs)" : "–")
            .contentTransition(.numericText(value: Double(state.latencyMs)))
          Text("ms").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
        }
        LatencyBars(quality: LatencyQuality(milliseconds: state.latencyMs), height: 11)
      }
      .accessibilityLabel(state.latencyMs > 0 ? "Latency \(state.latencyMs) milliseconds" : "Latency unknown")

      if let videoLabel {
        ReadingChip {
          Text(videoLabel.lines)
          if state.frameRate > 0 {
            Text("\(state.frameRate) fps").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
          }
        }
        .accessibilityLabel(videoLabel.spoken)
      }

      ReadingChip(highlighted: state.isUltra) {
        Image(systemName: state.isUltra ? "bolt.horizontal.fill" : "gauge.with.dots.needle.33percent")
          .font(.caption.weight(.bold))
          .foregroundStyle(state.isUltra ? WidgetStyle.brandSky : .white.opacity(0.75))
        Text(state.isUltra ? "Ultra" : "Standard")
      }

      Spacer(minLength: 4)
      EndSessionButton(compact: false)
    }
  }

  /// "1080p" from "1920×1080", the way people name a screen's resolution.
  private var videoLabel: (lines: String, spoken: String)? {
    guard let resolution = state.resolution else {
      return state.frameRate > 0 ? ("–", "\(state.frameRate) frames per second") : nil
    }
    let height = resolution.split(separator: "×").last.map(String.init) ?? resolution
    var spoken = "Resolution \(resolution)"
    if state.frameRate > 0 { spoken += ", \(state.frameRate) frames per second" }
    return ("\(height)p", spoken)
  }

  /// iOS pauses the stream while the app is in the background, which is
  /// usually when this card is seen. Say so, and how to pick it back up.
  private var pausedRow: some View {
    HStack(spacing: 8) {
      Label("Resume", systemImage: "play.fill")
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(WidgetStyle.brandBlue)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.white, in: Capsule())
      Text("Paused while JetKVM is in the background")
        .font(.caption)
        .foregroundStyle(.white.opacity(0.7))
        .lineLimit(2)
      Spacer(minLength: 4)
      EndSessionButton(compact: false)
    }
  }

  private var statusLine: some View {
    HStack(spacing: 10) {
      Image(systemName: state.phase.systemImage)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(state.phase == .failed ? phaseColor : .white)
        .frame(width: 22)
      Text(statusMessage)
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.88))
        .lineLimit(2)
      Spacer(minLength: 8)
      if state.phase != .ended {
        EndSessionButton(compact: false)
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
  }

  private var statusMessage: String {
    switch state.phase {
    case .connecting:
      return "Starting a secure stream…"
    case .reconnecting:
      return "Trying again (\(state.reconnectAttempt) of \(state.maxReconnectAttempts))…"
    case .paused:
      return "Paused in the background. Tap to resume."
    case .failed:
      return "Couldn't reach the device. Tap to try again."
    case .ended:
      if let since = state.connectedSince, let end = state.endedAt {
        return "Session ended after \(WidgetStyle.duration(end.timeIntervalSince(since)))"
      }
      return "Session ended"
    case .live:
      return ""
    }
  }
}

/// A frosted capsule holding one live reading on the Lock Screen.
struct ReadingChip<Content: View>: View {
  var highlighted = false
  @ViewBuilder var content: Content

  var body: some View {
    HStack(alignment: .center, spacing: 5) {
      content
    }
    .font(.subheadline.weight(.bold).monospacedDigit())
    .foregroundStyle(.white)
    .lineLimit(1)
    .padding(.horizontal, 10)
    .frame(height: 34)
    .background(.white.opacity(highlighted ? 0.2 : 0.12), in: Capsule())
    .overlay(Capsule().strokeBorder(.white.opacity(highlighted ? 0.3 : 0.14), lineWidth: 0.5))
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Pieces

/// How long the session has run: a live timer while streaming, frozen at the
/// moment it paused.
struct SessionTimeText: View {
  var state: KVMConnectionAttributes.ContentState

  var body: some View {
    if let since = state.connectedSince {
      if state.phase == .live {
        // A bounded range ticks every second on the Lock Screen, where the
        // open-ended timer style falls back to "<1 minute".
        Text(timerInterval: since...since.addingTimeInterval(12 * 3_600), countsDown: false)
          .monospacedDigit()
      } else {
        Text(Self.clock((state.pausedAt ?? state.endedAt ?? .now).timeIntervalSince(since)))
          .monospacedDigit()
      }
    } else {
      Text("–")
    }
  }

  /// "4:05" or "1:02:09", matching the live timer's format.
  static func clock(_ interval: TimeInterval) -> String {
    let total = max(0, Int(interval))
    let hours = total / 3_600
    let minutes = (total % 3_600) / 60
    let seconds = total % 60
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
      : String(format: "%d:%02d", minutes, seconds)
  }
}

/// A capsule with the session's phase: a green LIVE, a blue Reconnecting 1/3…
struct PhaseBadge: View {
  var state: KVMConnectionAttributes.ContentState
  var isStale: Bool
  /// On the blue Lock Screen card: a white capsule, so every status reads
  /// clearly against the brand colour.
  var onBrand = false

  var body: some View {
    let color = isStale ? WidgetStyle.unknown : WidgetStyle.color(for: state.phase)
    HStack(spacing: 5) {
      StatusDot(color: color, size: 6, glows: !isStale && !onBrand)
      Text(title)
        .font(.caption2.weight(.heavy))
        .textCase(.uppercase)
        .kerning(0.4)
        .lineLimit(1)
    }
    .foregroundStyle(onBrand ? WidgetStyle.brandMidnight : color)
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .background(onBrand ? Color.white : color.opacity(0.16), in: Capsule())
    .overlay(Capsule().strokeBorder(color.opacity(onBrand ? 0 : 0.35), lineWidth: 0.5))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
  }

  private var title: String {
    if isStale { return "Not updating" }
    if state.phase == .reconnecting {
      return "Retry \(state.reconnectAttempt)/\(state.maxReconnectAttempts)"
    }
    return state.phase.label
  }
}

struct UltraBadge: View {
  var body: some View {
    Label("Ultra", systemImage: "bolt.horizontal.fill")
      .font(.caption2.weight(.bold))
      .foregroundStyle(WidgetStyle.brandSky)
      .padding(.horizontal, 6)
      .padding(.vertical, 3)
      .background(WidgetStyle.brandBlue.opacity(0.25), in: Capsule())
  }
}

/// Ends the session from the Lock Screen or Dynamic Island.
struct EndSessionButton: View {
  var compact: Bool

  var body: some View {
    Button(intent: EndSessionIntent()) {
      Image(systemName: "xmark")
        .font(.system(size: compact ? 11 : 13, weight: .bold))
        .foregroundStyle(.white)
        .frame(width: compact ? 26 : 34, height: compact ? 26 : 34)
        .background(WidgetStyle.offline.opacity(0.85), in: Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("End Session")
  }
}

/// Latency in big type, or the phase when there's no live stream.
struct ExpandedTrailingReadout: View {
  var state: KVMConnectionAttributes.ContentState

  var body: some View {
    if state.phase == .live, state.latencyMs > 0 {
      VStack(alignment: .trailing, spacing: 2) {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
          Text("\(state.latencyMs)")
            .font(.title2.weight(.bold).monospacedDigit())
            .contentTransition(.numericText(value: Double(state.latencyMs)))
          Text("ms")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
        }
        LatencyBars(quality: LatencyQuality(milliseconds: state.latencyMs), height: 10)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Latency \(state.latencyMs) milliseconds")
    } else {
      Image(systemName: state.phase.systemImage)
        .font(.title3.weight(.semibold))
        .foregroundStyle(WidgetStyle.color(for: state.phase))
        .accessibilityLabel(state.phase.label)
    }
  }
}

/// One glanceable value beside the camera: latency while live, otherwise
/// what's happening.
struct CompactTrailingReadout: View {
  var state: KVMConnectionAttributes.ContentState

  var body: some View {
    switch state.phase {
    case .live where state.latencyMs > 0:
      Text("\(state.latencyMs)ms")
        .font(.caption.weight(.semibold).monospacedDigit())
        .foregroundStyle(WidgetStyle.color(for: LatencyQuality(milliseconds: state.latencyMs)))
        .contentTransition(.numericText(value: Double(state.latencyMs)))
        .accessibilityLabel("Latency \(state.latencyMs) milliseconds")
    case .reconnecting:
      Text("\(state.reconnectAttempt)/\(state.maxReconnectAttempts)")
        .font(.caption.weight(.semibold).monospacedDigit())
        .foregroundStyle(WidgetStyle.brandSky)
        .accessibilityLabel("Reconnecting, attempt \(state.reconnectAttempt)")
    default:
      Image(systemName: state.phase.systemImage)
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(WidgetStyle.color(for: state.phase))
        .accessibilityLabel(state.phase.label)
    }
  }
}
