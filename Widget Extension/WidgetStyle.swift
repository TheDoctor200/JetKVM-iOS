import SwiftUI
import WidgetKit

/// JetKVM's look for widgets: deep navy glass with the brand blue, and the
/// app's own status colors.
enum WidgetStyle {
  static let brandBlue = Color(red: 0x1D / 255, green: 0x4E / 255, blue: 0xD8 / 255)
  static let brandSky = Color(red: 0x60 / 255, green: 0xA5 / 255, blue: 0xFA / 255)
  /// Tailwind blue-900 and blue-950, the deep end of jetkvm.com's blue.
  static let brandDeep = Color(red: 0x1E / 255, green: 0x3A / 255, blue: 0x8A / 255)
  static let brandMidnight = Color(red: 0x17 / 255, green: 0x25 / 255, blue: 0x54 / 255)
  static let navy = Color(red: 0.04, green: 0.06, blue: 0.13)
  static let navyLight = Color(red: 0.08, green: 0.12, blue: 0.24)

  static let online = Color(red: 0.20, green: 0.84, blue: 0.48)
  static let offline = Color(red: 0.96, green: 0.33, blue: 0.36)
  static let attention = Color.orange
  static let unknown = Color.gray

  static let tileGradient = LinearGradient(
    colors: [brandSky, brandBlue],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
  )

  static func color(for status: WidgetDeviceStatus) -> Color {
    switch status {
    case .online: return online
    case .offline: return offline
    case .attention: return attention
    case .unknown: return unknown
    }
  }

  static func color(for phase: SessionPhase) -> Color {
    switch phase {
    case .live: return online
    case .connecting, .reconnecting: return brandSky
    case .paused: return attention
    case .ended: return unknown
    case .failed: return offline
    }
  }

  static func color(for quality: LatencyQuality) -> Color {
    switch quality {
    case .excellent: return online
    case .good: return Color(red: 0.55, green: 0.85, blue: 0.35)
    case .fair: return attention
    case .poor: return offline
    case .unknown: return unknown
    }
  }

  /// "5 min ago", relative to the timeline entry so it stays right as the
  /// widget's timeline moves on.
  static func relative(_ date: Date, to now: Date) -> String {
    if now.timeIntervalSince(date) < 60 { return "just now" }
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    return formatter.localizedString(for: date, relativeTo: now)
  }

  static func duration(_ seconds: TimeInterval) -> String {
    let formatter = DateComponentsFormatter()
    formatter.allowedUnits = seconds >= 3_600 ? [.hour, .minute] : [.minute, .second]
    formatter.unitsStyle = .abbreviated
    formatter.maximumUnitCount = 2
    return formatter.string(from: seconds) ?? ""
  }
}

/// The deep navy wash behind every home screen widget.
struct WidgetBackdrop: View {
  var body: some View {
    ZStack {
      LinearGradient(
        colors: [WidgetStyle.navyLight, WidgetStyle.navy],
        startPoint: .top,
        endPoint: .bottom
      )
      RadialGradient(
        colors: [WidgetStyle.brandBlue.opacity(0.45), .clear],
        center: .topTrailing,
        startRadius: 4,
        endRadius: 220
      )
    }
  }
}

/// The Live Activity's Lock Screen surface: JetKVM blue fading to midnight,
/// lit from the top corner, with the site's dot grid. Darker toward the
/// bottom so white text stays easy to read.
struct LiveActivityBackdrop: View {
  /// Washes the corner glow toward the session's status, such as red when it fails.
  var glow: Color = WidgetStyle.brandSky

  var body: some View {
    ZStack {
      LinearGradient(
        colors: [WidgetStyle.brandBlue, WidgetStyle.brandDeep, WidgetStyle.brandMidnight],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )
      RadialGradient(
        colors: [glow.opacity(0.45), .clear],
        center: .topTrailing,
        startRadius: 0,
        endRadius: 240
      )
      DotGrid(spacing: 14, dotSize: 1.4)
        .fill(.white.opacity(0.13))
        .mask(
          LinearGradient(colors: [.white, .white.opacity(0.25), .clear], startPoint: .topTrailing, endPoint: .bottomLeading)
        )
    }
    .accessibilityHidden(true)
  }
}

/// An even grid of dots, as one shape so it renders as a single fill.
struct DotGrid: Shape {
  var spacing: CGFloat
  var dotSize: CGFloat

  func path(in rect: CGRect) -> Path {
    var path = Path()
    var y = rect.minY + spacing / 2
    while y < rect.maxY {
      var x = rect.minX + spacing / 2
      while x < rect.maxX {
        path.addEllipse(in: CGRect(x: x - dotSize / 2, y: y - dotSize / 2, width: dotSize, height: dotSize))
        x += spacing
      }
      y += spacing
    }
    return path
  }
}

/// JetKVM's mark and name, small, as the Live Activity's byline.
struct JetKVMWordmark: View {
  var body: some View {
    HStack(spacing: 5) {
      JetKVMGlyph()
        .fill(WidgetStyle.brandBlue)
        .frame(width: 16, height: 16)
        .background(.white, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
      Text("JetKVM")
        .font(.caption.weight(.bold))
        .kerning(-0.2)
        .foregroundStyle(.white.opacity(0.9))
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("JetKVM")
  }
}

/// The device's symbol on a rounded blue tile, like the app's device list.
struct DeviceSymbolTile: View {
  var symbol: String
  var size: CGFloat = 36

  var body: some View {
    Image(systemName: symbol)
      .font(.system(size: size * 0.46, weight: .semibold))
      .foregroundStyle(.white)
      .frame(width: size, height: size)
      .background(WidgetStyle.tileGradient, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
          .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
      }
      .widgetAccentable()
      .accessibilityHidden(true)
  }
}

/// A glowing dot for a device's status.
struct StatusDot: View {
  var color: Color
  var size: CGFloat = 8
  var glows = true

  var body: some View {
    Circle()
      .fill(color)
      .frame(width: size, height: size)
      .shadow(color: glows ? color.opacity(0.8) : .clear, radius: size * 0.6)
      .accessibilityHidden(true)
  }
}

/// Four rising bars for latency, like a signal meter.
struct LatencyBars: View {
  var quality: LatencyQuality
  var height: CGFloat = 12

  var body: some View {
    HStack(alignment: .bottom, spacing: 1.5) {
      ForEach(0..<4, id: \.self) { index in
        Capsule()
          .fill(index < quality.bars ? WidgetStyle.color(for: quality) : Color.white.opacity(0.2))
          .frame(width: 3, height: height * CGFloat(index + 1) / 4)
      }
    }
    .frame(height: height, alignment: .bottom)
    .accessibilityHidden(true)
  }
}

/// The last picture of a device's screen, which the app saves at the end of
/// a session. Hidden while the phone is locked.
struct ScreenPreviewImage: View {
  var deviceID: String

  var body: some View {
    if let data = WidgetSnapshotStore.previewData(for: deviceID), let image = UIImage(data: data) {
      Image(uiImage: image)
        .resizable()
        .fullColorInAccentedMode()
        .aspectRatio(contentMode: .fill)
        .privacySensitive()
        .accessibilityLabel("Last screen")
    }
  }

  static func exists(for deviceID: String) -> Bool {
    guard let url = WidgetSnapshotStore.previewURL(for: deviceID) else { return false }
    return FileManager.default.fileExists(atPath: url.path)
  }
}

extension Image {
  /// Keeps photos in full color on a tinted home screen (iOS 18 and later).
  @ViewBuilder
  func fullColorInAccentedMode() -> some View {
    if #available(iOS 18.0, *) {
      self.widgetAccentedRenderingMode(.fullColor)
    } else {
      self
    }
  }
}
