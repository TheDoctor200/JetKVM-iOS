import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Timeline

struct DeviceEntry: TimelineEntry {
  var date: Date
  var device: WidgetDevice?
  var isActive: Bool
}

struct DeviceProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> DeviceEntry {
    DeviceEntry(date: .now, device: WidgetSnapshot.placeholder.devices.first, isActive: false)
  }

  func snapshot(for configuration: SelectDeviceIntent, in context: Context) async -> DeviceEntry {
    if context.isPreview, WidgetSnapshotStore.load().devices.isEmpty {
      return placeholder(in: context)
    }
    return entry(for: configuration, at: .now)
  }

  func timeline(for configuration: SelectDeviceIntent, in context: Context) async -> Timeline<DeviceEntry> {
    // The data only changes when the app writes it (and reloads widgets then),
    // so the entries here just keep "checked 5 min ago" text moving.
    let now = Date.now
    let entries = (0..<12).map { step in
      entry(for: configuration, at: now.addingTimeInterval(Double(step) * 15 * 60))
    }
    return Timeline(entries: entries, policy: .after(now.addingTimeInterval(3 * 3_600)))
  }

  private func entry(for configuration: SelectDeviceIntent, at date: Date) -> DeviceEntry {
    let snapshot = WidgetSnapshotStore.load()
    let device = snapshot.device(id: configuration.device?.id) ?? snapshot.mostRecentDevice
    return DeviceEntry(date: date, device: device, isActive: device != nil && device?.id == snapshot.activeDeviceID)
  }
}

// MARK: - Widget

/// One device: its status, last session, and last screen, with a tap to
/// connect. Also available on the Lock Screen.
struct DeviceWidget: Widget {
  static let kind = "com.jetcontrol.app.device"

  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: Self.kind, intent: SelectDeviceIntent.self, provider: DeviceProvider()) { entry in
      DeviceWidgetView(entry: entry)
    }
    .configurationDisplayName("Device")
    .description("See whether a JetKVM is online and jump straight into its screen.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

struct DeviceWidgetView: View {
  var entry: DeviceEntry
  @Environment(\.widgetFamily) private var family

  var body: some View {
    Group {
      if let device = entry.device {
        switch family {
        case .accessoryCircular:
          DeviceCircularView(device: device, isActive: entry.isActive)
            .containerBackground(for: .widget) { Color.clear }
        case .accessoryRectangular:
          DeviceRectangularView(device: device, isActive: entry.isActive, now: entry.date)
            .containerBackground(for: .widget) { Color.clear }
        case .accessoryInline:
          DeviceInlineView(device: device, isActive: entry.isActive)
            .containerBackground(for: .widget) { Color.clear }
        case .systemMedium: DeviceMediumView(device: device, isActive: entry.isActive, now: entry.date)
        default: DeviceSmallView(device: device, isActive: entry.isActive, now: entry.date)
        }
      } else {
        EmptyDevicesView(family: family)
      }
    }
    .widgetURL(entry.device.map { AppDeepLink.session(deviceID: $0.id).url } ?? AppDeepLink.home.url)
  }
}

// MARK: - Home Screen

struct DeviceSmallView: View {
  var device: WidgetDevice
  var isActive: Bool
  var now: Date

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top) {
        DeviceSymbolTile(symbol: device.symbol, size: 38)
        Spacer()
        if isActive {
          LiveCapsule()
        } else {
          StatusDot(color: WidgetStyle.color(for: device.status), size: 9)
            .padding(6)
        }
      }

      Spacer(minLength: 6)

      Text(device.name)
        .font(.headline)
        .foregroundStyle(.white)
        .lineLimit(2)
        .minimumScaleFactor(0.85)

      StatusLine(device: device, isActive: isActive)
        .padding(.top, 2)

      Text(lastUsedText)
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.55))
        .lineLimit(1)
        .padding(.top, 1)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .containerBackground(for: .widget) {
      ZStack {
        WidgetBackdrop()
        if device.hasScreenPreview {
          ScreenPreviewImage(deviceID: device.id)
            .opacity(0.35)
            .blur(radius: 1)
          LinearGradient(
            colors: [WidgetStyle.navy.opacity(0.2), WidgetStyle.navy.opacity(0.95)],
            startPoint: .top,
            endPoint: .bottom
          )
        }
      }
    }
  }

  private var lastUsedText: String {
    if isActive { return "In session now" }
    if let last = device.lastSessionAt { return "Used \(WidgetStyle.relative(last, to: now))" }
    return device.connectionName
  }
}

struct DeviceMediumView: View {
  var device: WidgetDevice
  var isActive: Bool
  var now: Date

  var body: some View {
    HStack(spacing: 14) {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 10) {
          DeviceSymbolTile(symbol: device.symbol, size: 36)
          VStack(alignment: .leading, spacing: 1) {
            Text(device.name)
              .font(.headline)
              .foregroundStyle(.white)
              .lineLimit(1)
              .minimumScaleFactor(0.7)
            Label(device.connectionName, systemImage: device.connectionSymbol)
              .font(.caption2)
              .foregroundStyle(.white.opacity(0.6))
              .lineLimit(1)
          }
        }

        Spacer(minLength: 8)

        StatusLine(device: device, isActive: isActive)

        HStack(spacing: 10) {
          if let resolution = device.lastResolution {
            Stat(systemImage: "display", text: resolution)
          }
          if let latency = device.lastLatencyMs, latency > 0 {
            Stat(systemImage: "timer", text: "\(latency) ms")
          }
        }
        .padding(.top, 4)

        Text(lastUsedText)
          .font(.caption2)
          .foregroundStyle(.white.opacity(0.5))
          .lineLimit(1)
          .padding(.top, 3)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      ScreenPreviewCard(device: device, isActive: isActive)
    }
    .containerBackground(for: .widget) { WidgetBackdrop() }
  }

  private var lastUsedText: String {
    if isActive { return "In session now" }
    guard let last = device.lastSessionAt else { return "Not used yet" }
    var text = "Used \(WidgetStyle.relative(last, to: now))"
    if let duration = device.lastSessionDuration, duration >= 1 {
      text += " · \(WidgetStyle.duration(duration))"
    }
    return text
  }
}

/// The last screen in a little monitor frame, with a Connect button on it.
struct ScreenPreviewCard: View {
  var device: WidgetDevice
  var isActive: Bool

  var body: some View {
    ZStack(alignment: .bottom) {
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(.black.opacity(0.55))
        .overlay {
          if device.hasScreenPreview {
            ScreenPreviewImage(deviceID: device.id)
          } else {
            VStack(spacing: 6) {
              Image(systemName: device.status == .offline ? "display.trianglebadge.exclamationmark" : "display")
                .font(.title2)
                .foregroundStyle(WidgetStyle.brandSky.opacity(0.8))
              Text("No preview yet")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.5))
            }
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
        }

      Link(destination: AppDeepLink.session(deviceID: device.id).url) {
        Label(isActive ? "Resume" : "Connect", systemImage: isActive ? "play.fill" : "arrow.right")
          .font(.caption.weight(.bold))
          .foregroundStyle(.white)
          .padding(.horizontal, 12)
          .padding(.vertical, 6)
          .background(WidgetStyle.tileGradient, in: Capsule())
          .shadow(color: WidgetStyle.brandBlue.opacity(0.6), radius: 6, y: 2)
          .widgetAccentable()
      }
      .padding(8)
    }
    .aspectRatio(16 / 11, contentMode: .fit)
  }
}

struct StatusLine: View {
  var device: WidgetDevice
  var isActive: Bool

  var body: some View {
    let status = isActive ? WidgetDeviceStatus.online : device.status
    HStack(spacing: 5) {
      StatusDot(color: WidgetStyle.color(for: status), size: 7)
      Text(isActive ? "Connected" : status.label)
        .font(.caption.weight(.semibold))
        .foregroundStyle(WidgetStyle.color(for: status))
        .lineLimit(1)
    }
    .accessibilityElement(children: .combine)
  }
}

struct Stat: View {
  var systemImage: String
  var text: String

  var body: some View {
    Label(text, systemImage: systemImage)
      .font(.caption2.weight(.medium).monospacedDigit())
      .foregroundStyle(.white.opacity(0.7))
      .labelStyle(CompactLabelStyle())
      .lineLimit(1)
  }
}

struct CompactLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 3) {
      configuration.icon
      configuration.title
    }
  }
}

struct LiveCapsule: View {
  var body: some View {
    HStack(spacing: 4) {
      StatusDot(color: WidgetStyle.online, size: 6)
      Text("LIVE")
        .font(.caption2.weight(.heavy))
        .kerning(0.5)
    }
    .foregroundStyle(WidgetStyle.online)
    .padding(.horizontal, 7)
    .padding(.vertical, 3)
    .background(WidgetStyle.online.opacity(0.16), in: Capsule())
    .accessibilityLabel("In session")
  }
}

// MARK: - Lock Screen

struct DeviceCircularView: View {
  var device: WidgetDevice
  var isActive: Bool

  var body: some View {
    ZStack {
      AccessoryWidgetBackground()
      VStack(spacing: 1) {
        Image(systemName: device.symbol)
          .font(.system(size: 18, weight: .semibold))
          .widgetAccentable()
        Image(systemName: isActive ? "dot.radiowaves.left.and.right" : device.status.systemImage)
          .font(.system(size: 10, weight: .bold))
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(device.name), \(isActive ? "in session" : device.status.label)")
  }
}

struct DeviceRectangularView: View {
  var device: WidgetDevice
  var isActive: Bool
  var now: Date

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: device.symbol)
        .font(.title2.weight(.semibold))
        .widgetAccentable()
        .frame(width: 28)
      VStack(alignment: .leading, spacing: 1) {
        Text(device.name)
          .font(.headline)
          .widgetAccentable()
          .lineLimit(1)
        Label(isActive ? "In session" : device.status.label,
              systemImage: isActive ? "dot.radiowaves.left.and.right" : device.status.systemImage)
          .font(.caption)
          .lineLimit(1)
        if let last = device.lastSessionAt, !isActive {
          Text("Used \(WidgetStyle.relative(last, to: now))")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
      Spacer(minLength: 0)
    }
  }
}

struct DeviceInlineView: View {
  var device: WidgetDevice
  var isActive: Bool

  var body: some View {
    Label("\(device.name) · \(isActive ? "In session" : device.status.label)", systemImage: device.symbol)
  }
}

// MARK: - Empty

struct EmptyDevicesView: View {
  var family: WidgetFamily

  var body: some View {
    switch family {
    case .accessoryCircular:
      ZStack {
        AccessoryWidgetBackground()
        Image(systemName: "plus").font(.title3.weight(.semibold))
      }
      .accessibilityLabel("Add a JetKVM")
      .containerBackground(for: .widget) { Color.clear }
    case .accessoryRectangular, .accessoryInline:
      Label("Add a JetKVM", systemImage: "plus.circle")
        .containerBackground(for: .widget) { Color.clear }
    default:
      VStack(spacing: 8) {
        Image(systemName: "plus.rectangle.on.rectangle")
          .font(.title)
          .foregroundStyle(WidgetStyle.brandSky)
          .widgetAccentable()
        Text("Add a JetKVM")
          .font(.headline)
          .foregroundStyle(.white)
        Text("Open the app to add your first device.")
          .font(.caption)
          .foregroundStyle(.white.opacity(0.6))
          .multilineTextAlignment(.center)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .containerBackground(for: .widget) { WidgetBackdrop() }
    }
  }
}
