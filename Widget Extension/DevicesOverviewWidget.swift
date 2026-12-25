import SwiftUI
import WidgetKit

struct OverviewEntry: TimelineEntry {
  var date: Date
  var snapshot: WidgetSnapshot
}

struct OverviewProvider: TimelineProvider {
  func placeholder(in context: Context) -> OverviewEntry {
    OverviewEntry(date: .now, snapshot: .placeholder)
  }

  func getSnapshot(in context: Context, completion: @escaping (OverviewEntry) -> Void) {
    let snapshot = WidgetSnapshotStore.load()
    completion(OverviewEntry(date: .now, snapshot: context.isPreview && snapshot.devices.isEmpty ? .placeholder : snapshot))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<OverviewEntry>) -> Void) {
    let snapshot = WidgetSnapshotStore.load()
    let now = Date.now
    let entries = (0..<12).map { step in
      OverviewEntry(date: now.addingTimeInterval(Double(step) * 15 * 60), snapshot: snapshot)
    }
    completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(3 * 3_600))))
  }
}

/// Every saved JetKVM at a glance, each one a tap away.
struct DevicesOverviewWidget: Widget {
  static let kind = "com.jetcontrol.app.devices"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: Self.kind, provider: OverviewProvider()) { entry in
      DevicesOverviewView(entry: entry)
    }
    .configurationDisplayName("All Devices")
    .description("Which of your JetKVMs are online, with one tap to connect.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

struct DevicesOverviewView: View {
  var entry: OverviewEntry
  @Environment(\.widgetFamily) private var family

  private var snapshot: WidgetSnapshot { entry.snapshot }

  var body: some View {
    if snapshot.devices.isEmpty {
      EmptyDevicesView(family: family)
        .widgetURL(AppDeepLink.home.url)
    } else if family == .systemMedium, snapshot.devices.count == 1, let device = snapshot.devices.first {
      // One device fills the space better as the Device widget's layout.
      DeviceMediumView(device: device, isActive: device.id == snapshot.activeDeviceID, now: entry.date)
        .widgetURL(AppDeepLink.session(deviceID: device.id).url)
    } else {
      content
        .containerBackground(for: .widget) { WidgetBackdrop() }
    }
  }

  @ViewBuilder
  private var content: some View {
    switch family {
    case .systemSmall:
      OverviewSmallView(snapshot: snapshot)
        .widgetURL(AppDeepLink.home.url)
    case .systemLarge:
      VStack(alignment: .leading, spacing: 10) {
        OverviewHeader(snapshot: snapshot, now: entry.date)
        let others = snapshot.devices.filter { $0.id != snapshot.mostRecentDevice?.id }
        if let hero = snapshot.mostRecentDevice {
          Link(destination: AppDeepLink.session(deviceID: hero.id).url) {
            OverviewHeroCard(device: hero, isActive: hero.id == snapshot.activeDeviceID, now: entry.date)
              // With nothing else to list, the screen gets all the room.
              .frame(maxHeight: others.isEmpty ? .infinity : 170)
          }
        }
        if !others.isEmpty {
          VStack(spacing: 6) {
            ForEach(others.prefix(3)) { device in
              Link(destination: AppDeepLink.session(deviceID: device.id).url) {
                OverviewRow(device: device, isActive: device.id == snapshot.activeDeviceID, now: entry.date)
              }
            }
          }
          Spacer(minLength: 0)
        }
        if others.count > 3 {
          Text("+\(others.count - 3) more in the app")
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.5))
            .frame(maxWidth: .infinity)
        }
      }
    default:
      VStack(alignment: .leading, spacing: 10) {
        OverviewHeader(snapshot: snapshot, now: entry.date)
        if snapshot.devices.count <= 2 {
          // Room to spare: full rows, with screen previews.
          VStack(spacing: 6) {
            ForEach(snapshot.devices) { device in
              Link(destination: AppDeepLink.session(deviceID: device.id).url) {
                OverviewRow(device: device, isActive: device.id == snapshot.activeDeviceID, now: entry.date)
              }
            }
          }
        } else {
          LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(snapshot.devices.prefix(4)) { device in
              Link(destination: AppDeepLink.session(deviceID: device.id).url) {
                OverviewTile(device: device, isActive: device.id == snapshot.activeDeviceID)
              }
            }
          }
        }
        Spacer(minLength: 0)
      }
    }
  }
}

/// The device used last, big: its screen, name, and status.
struct OverviewHeroCard: View {
  var device: WidgetDevice
  var isActive: Bool
  var now: Date

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      Color.black.opacity(0.5)
        .overlay {
          if device.hasScreenPreview {
            ScreenPreviewImage(deviceID: device.id)
          } else {
            Image(systemName: "display")
              .font(.system(size: 44, weight: .light))
              .foregroundStyle(WidgetStyle.brandSky.opacity(0.5))
          }
        }
        .clipped()

      LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)

      HStack(alignment: .bottom, spacing: 10) {
        DeviceSymbolTile(symbol: device.symbol, size: 34)
        VStack(alignment: .leading, spacing: 2) {
          Text(device.name)
            .font(.headline)
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
              StatusLine(device: device, isActive: isActive)
              if let resolution = device.lastResolution {
                Stat(systemImage: "display", text: resolution)
              }
            }
            StatusLine(device: device, isActive: isActive)
          }
        }
        Spacer(minLength: 6)
        Label(isActive ? "Resume" : "Connect", systemImage: isActive ? "play.fill" : "arrow.right")
          .font(.caption.weight(.bold))
          .foregroundStyle(.white)
          .padding(.horizontal, 12)
          .padding(.vertical, 7)
          .background(WidgetStyle.tileGradient, in: Capsule())
          .shadow(color: WidgetStyle.brandBlue.opacity(0.6), radius: 6, y: 2)
          .widgetAccentable()
      }
      .padding(12)
    }
    .frame(maxWidth: .infinity, minHeight: 140)
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .strokeBorder(isActive ? WidgetStyle.online.opacity(0.6) : .white.opacity(0.14), lineWidth: isActive ? 1 : 0.75)
    }
  }
}

/// "JetKVM · 2 of 3 online · checked 5 min ago"
struct OverviewHeader: View {
  var snapshot: WidgetSnapshot
  var now: Date

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "display.2")
        .font(.caption.weight(.bold))
        .foregroundStyle(.white)
        .frame(width: 22, height: 22)
        .background(WidgetStyle.tileGradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .widgetAccentable()
        .accessibilityHidden(true)
      Text("JetKVM")
        .font(.subheadline.weight(.bold))
        .foregroundStyle(.white)
      Spacer()
      Text("\(snapshot.onlineCount) of \(snapshot.devices.count) online")
        .font(.caption.weight(.semibold))
        .foregroundStyle(snapshot.onlineCount > 0 ? WidgetStyle.online : .white.opacity(0.6))
      if let checked = snapshot.devices.compactMap(\.checkedAt).max() {
        Text("· \(WidgetStyle.relative(checked, to: now))")
          .font(.caption)
          .foregroundStyle(.white.opacity(0.45))
          .lineLimit(1)
      }
    }
  }
}

struct OverviewTile: View {
  var device: WidgetDevice
  var isActive: Bool

  var body: some View {
    HStack(spacing: 8) {
      DeviceSymbolTile(symbol: device.symbol, size: 30)
      VStack(alignment: .leading, spacing: 2) {
        Text(device.name)
          .font(.caption.weight(.semibold))
          .foregroundStyle(.white)
          .lineLimit(1)
        StatusLine(device: device, isActive: isActive)
          .font(.caption2)
      }
      Spacer(minLength: 0)
    }
    .padding(8)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(isActive ? WidgetStyle.online.opacity(0.6) : .white.opacity(0.08), lineWidth: isActive ? 1 : 0.5)
    }
  }
}

struct OverviewRow: View {
  var device: WidgetDevice
  var isActive: Bool
  var now: Date

  var body: some View {
    HStack(spacing: 10) {
      DeviceSymbolTile(symbol: device.symbol, size: 34)
      VStack(alignment: .leading, spacing: 2) {
        Text(device.name)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.white)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
        Text(detail)
          .font(.caption2)
          .foregroundStyle(.white.opacity(0.55))
          .lineLimit(1)
      }
      Spacer(minLength: 6)
      if isActive {
        LiveCapsule()
      } else {
        StatusLine(device: device, isActive: false)
      }
      if device.hasScreenPreview {
        ScreenPreviewImage(deviceID: device.id)
          .frame(width: 52, height: 32)
          .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
              .strokeBorder(.white.opacity(0.15), lineWidth: 0.5)
          }
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
  }

  private var detail: String {
    var parts = [device.connectionName]
    if let last = device.lastSessionAt {
      parts.append("used \(WidgetStyle.relative(last, to: now))")
    } else if let resolution = device.lastResolution {
      parts.append(resolution)
    }
    return parts.joined(separator: " · ")
  }
}

/// A ring of how many devices are online.
struct OverviewSmallView: View {
  var snapshot: WidgetSnapshot

  private var fraction: Double {
    snapshot.devices.isEmpty ? 0 : Double(snapshot.onlineCount) / Double(snapshot.devices.count)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        ZStack {
          Circle()
            .stroke(.white.opacity(0.12), lineWidth: 7)
          Circle()
            .trim(from: 0, to: fraction)
            .stroke(
              AngularGradient(colors: [WidgetStyle.brandSky, WidgetStyle.online, WidgetStyle.brandSky], center: .center),
              style: StrokeStyle(lineWidth: 7, lineCap: .round)
            )
            .rotationEffect(.degrees(-90))
            .widgetAccentable()
          VStack(spacing: 0) {
            Text("\(snapshot.onlineCount)")
              .font(.title2.weight(.bold).monospacedDigit())
              .foregroundStyle(.white)
            Text("of \(snapshot.devices.count)")
              .font(.caption2.weight(.semibold))
              .foregroundStyle(.white.opacity(0.55))
          }
        }
        .frame(width: 66, height: 66)
        Spacer()
      }
      Spacer(minLength: 0)
      Text(snapshot.onlineCount == 1 ? "Device online" : "Devices online")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
      HStack(spacing: 4) {
        ForEach(snapshot.devices.prefix(6)) { device in
          StatusDot(color: WidgetStyle.color(for: device.status), size: 7, glows: false)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(snapshot.onlineCount) of \(snapshot.devices.count) JetKVM devices online")
  }
}
