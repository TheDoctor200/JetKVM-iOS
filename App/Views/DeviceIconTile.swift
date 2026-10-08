import SwiftUI
import UIKit

/// The rounded device badge used in lists, cards, and previews.
///
/// Earlier versions layered a tinted rectangle over a desaturated photo of the
/// hardware, which at thumbnail size collapsed into an indistinct coloured blob.
/// A symbol on a clean gradient stays legible at every size and tells the three
/// connection types apart at a glance.
struct DeviceIconTile: View {
  var symbol: String
  var customImage: UIImage?
  let theme: AppTheme
  var size: CGFloat = 52

  /// Grows the tile with the user's text size so it stays in proportion to the
  /// label beside it, capped so the largest accessibility sizes do not leave a
  /// tile wider than the row it sits in.
  @ScaledMetric(relativeTo: .headline) private var typeScale: CGFloat = 1
  private var scaledSize: CGFloat { size * min(typeScale, 1.5) }

  /// Draws whatever the device has been given: a photo, a chosen symbol, or the
  /// default for how it connects.
  init(device: KVMDevice, theme: AppTheme, size: CGFloat = 52) {
    self.symbol = device.effectiveSymbol
    self.customImage = device.iconImageData.flatMap(UIImage.init(data:))
    self.theme = theme
    self.size = size
  }

  init(connectionType: ConnectionType, theme: AppTheme, size: CGFloat = 52) {
    switch connectionType {
    case .local: self.symbol = "server.rack"
    case .cloud: self.symbol = "cloud.fill"
    case .tailscale: self.symbol = "lock.shield.fill"
    }
    self.customImage = nil
    self.theme = theme
    self.size = size
  }

  private var cornerRadius: CGFloat { scaledSize * 0.28 }

  var body: some View {
    Group {
      if let customImage {
        Image(uiImage: customImage)
          .resizable()
          .scaledToFill()
          .frame(width: scaledSize, height: scaledSize)
          .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
          .overlay {
            // Keeps a light photo from dissolving into a light card.
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
              .strokeBorder(.white.opacity(0.18), lineWidth: 1)
          }
      } else {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
          .fill(theme.prominentGradient)
          .frame(width: scaledSize, height: scaledSize)
          .overlay {
            if theme.hasSheen {
              ThemeSheen()
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .opacity(0.28)
              RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                  LinearGradient(colors: theme.swatchColors, startPoint: .topLeading, endPoint: .bottomTrailing),
                  lineWidth: 1.5
                )
            }
          }
          .overlay {
            Image(systemName: symbol)
              .font(.system(size: scaledSize * 0.4, weight: .semibold))
              .foregroundStyle(.white)
          }
      }
    }
    .accessibilityHidden(true)
  }
}

/// Small coloured dot plus label describing whether a device is reachable.
struct ReachabilityBadge: View {
  let reachability: DeviceReachability
  var showsLabel = true
  @State private var phase = 0.0

  var body: some View {
    HStack(spacing: 5) {
      Circle()
        .fill(reachability.color)
        .frame(width: 7, height: 7)
        .opacity(reachability == .checking ? (phase == 0 ? 0.3 : 1.0) : 1.0)
        .scaleEffect(reachability == .online ? (phase == 0 ? 0.8 : 1.1) : 1.0)
        .animation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true), value: phase)
        .onAppear {
          phase = 1.0
        }
      if showsLabel {
        Text(reachability.label)
          .font(.caption2.weight(.medium))
          .foregroundStyle(.secondary)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Status: \(reachability.label)")
  }
}
