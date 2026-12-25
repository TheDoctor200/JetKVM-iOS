import SwiftUI

/// Small uppercase heading with a tinted symbol, used above each settings card.
struct SettingsSectionHeader: View {
  let title: String
  let systemImage: String
  let tint: Color

  var body: some View {
    HStack(spacing: 7) {
      Image(systemName: systemImage)
        .font(.caption.weight(.bold))
        .foregroundStyle(tint)
      Text(title.uppercased())
        .font(.caption.weight(.bold))
        .foregroundStyle(.secondary)
        .kerning(0.6)
    }
    .padding(.horizontal, 4)
  }
}

/// A settings row label: tinted symbol tile, title, and a one-line explanation.
struct SettingsToggleLabel: View {
  let title: String
  let subtitle: String
  let systemImage: String
  let tint: Color

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: systemImage)
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(tint)
        .frame(width: 30, height: 30)
        .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(.subheadline.weight(.medium))
          .foregroundStyle(.primary)
        Text(subtitle)
          .font(.caption2)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// Tiles and cards dip slightly while pressed.
struct SettingsTilePressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.96 : 1)
      .opacity(configuration.isPressed ? 0.85 : 1)
      .animation(.snappy(duration: 0.16), value: configuration.isPressed)
  }
}
