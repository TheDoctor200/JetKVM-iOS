import SwiftUI

/// One saved device on the home screen: the last picture of its screen, its
/// name and status, and a menu with the other ways to connect.
///
/// Tap to connect; touch and hold (or the ••• button) for more.
struct DeviceSnapshotCard: View {
  let device: KVMDevice
  let snapshot: ScreenSnapshotCache.Snapshot?
  let reachability: DeviceReachability
  let lastUsed: Date?
  let isFavorite: Bool
  let theme: AppTheme
  let colorScheme: ColorScheme
  let actions: DeviceActions

  var body: some View {
    Button {
      actions.onConnect(.saved)
    } label: {
      VStack(alignment: .leading, spacing: 10) {
        screen
        caption
      }
    }
    .buttonStyle(SnapshotCardButtonStyle(theme: theme, colorScheme: colorScheme))
    .contextMenu { DeviceActionsMenu(isFavorite: isFavorite, actions: actions) } preview: {
      screen
        .frame(width: 320)
        .environment(\.colorScheme, colorScheme)
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(accessibilityLabel)
    .accessibilityHint("Tap to connect. Touch and hold for more actions.")
    .accessibilityActions { DeviceAccessibilityActions(isFavorite: isFavorite, actions: actions) }
    // A sibling of the card's button rather than inside its label, so a tap
    // here opens the menu instead of connecting.
    .overlay(alignment: .bottomTrailing) {
      Menu {
        DeviceActionsMenu(isFavorite: isFavorite, actions: actions)
      } label: {
        Image(systemName: "ellipsis")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.secondary)
          .frame(width: 36, height: 36)
          .contentShape(Rectangle())
      }
      .accessibilityLabel("More actions for \(device.name)")
      .padding(.trailing, 4)
      .padding(.bottom, 6)
    }
  }

  // MARK: Screen

  private var screen: some View {
    Color.clear
      .aspectRatio(16 / 10, contentMode: .fit)
      .overlay {
        if let snapshot {
          Image(uiImage: snapshot.image)
            .resizable()
            .scaledToFill()
            .transition(.opacity)
        } else {
          placeholder
        }
      }
      .overlay(alignment: .topLeading) {
        statusDot.padding(8)
      }
      .overlay(alignment: .topTrailing) {
        if isFavorite {
          Image(systemName: "star.fill")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.yellow)
            .padding(6)
            .background(.ultraThinMaterial, in: Circle())
            .padding(8)
            .transition(.scale.combined(with: .opacity))
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
      }
      .animation(.smooth, value: snapshot?.takenAt)
      .animation(.bouncy, value: isFavorite)
  }

  /// No picture yet (never connected, or snapshots are off): the device's
  /// icon on the theme's colours.
  private var placeholder: some View {
    ZStack {
      LinearGradient(
        colors: [theme.accent.opacity(colorScheme == .dark ? 0.32 : 0.2), theme.secondaryAccent.opacity(0.12)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )
      DeviceIconTile(device: device, theme: theme, size: 44)
    }
  }

  private var statusDot: some View {
    Circle()
      .fill(reachability.color)
      .frame(width: 8, height: 8)
      .padding(5)
      .background(.ultraThinMaterial, in: Circle())
  }

  // MARK: Caption

  private var caption: some View {
    HStack(alignment: .top, spacing: 4) {
      VStack(alignment: .leading, spacing: 2) {
        Text(device.name)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.primary)
          .lineLimit(1)
        Text(detailLine)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer(minLength: 30)
    }
    .padding(.horizontal, 2)
  }

  private var detailLine: String {
    DeviceStatusLine.text(
      device: device,
      reachability: reachability,
      snapshotDate: snapshot?.takenAt,
      lastUsed: lastUsed
    )
  }

  private var accessibilityLabel: String {
    DeviceStatusLine.accessibilityLabel(
      device: device,
      reachability: reachability,
      isFavorite: isFavorite,
      snapshotDate: snapshot?.takenAt
    )
  }
}

/// Card chrome and its pressed state, read from the button's own tracking so it
/// never fights the long press that opens the menu.
private struct SnapshotCardButtonStyle: ButtonStyle {
  let theme: AppTheme
  let colorScheme: ColorScheme

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .padding(8)
      .background(
        ThemedCardBackground(
          theme: theme,
          colorScheme: colorScheme,
          cornerRadius: 20,
          isHighlighted: configuration.isPressed
        )
      )
      .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 20, style: .continuous))
      .scaleEffect(configuration.isPressed ? 0.97 : 1)
      .animation(.bouncy(duration: 0.15), value: configuration.isPressed)
  }
}
