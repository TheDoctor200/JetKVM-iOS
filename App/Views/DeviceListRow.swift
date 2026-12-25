import SwiftUI

/// One saved device in the Icon List layout: its icon with a status dot, its
/// name, and a line about its status. Tap to connect; touch and hold (or the
/// ••• button) for the other ways to connect and more.
struct DeviceListRow: View {
  let device: KVMDevice
  let reachability: DeviceReachability
  let lastUsed: Date?
  let isFavorite: Bool
  let theme: AppTheme
  let actions: DeviceActions

  var body: some View {
    Button {
      actions.onConnect(.saved)
    } label: {
      HStack(spacing: 12) {
        DeviceIconTile(device: device, theme: theme, size: 44)
          .overlay(alignment: .bottomTrailing) {
            Circle()
              .fill(reachability.color)
              .frame(width: 11, height: 11)
              .overlay(Circle().strokeBorder(.background, lineWidth: 2))
              .offset(x: 3, y: 3)
          }

        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 5) {
            Text(device.name)
              .font(.body.weight(.semibold))
              .foregroundStyle(.primary)
              .lineLimit(1)
            if isFavorite {
              Image(systemName: "star.fill")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.yellow)
                .transition(.scale.combined(with: .opacity))
            }
          }
          Text(DeviceStatusLine.text(
            device: device,
            reachability: reachability,
            snapshotDate: nil,
            lastUsed: lastUsed,
            includesConnection: true
          ))
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(1)
        }

        Spacer(minLength: 44)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .contentShape(Rectangle())
    }
    .buttonStyle(DeviceListRowButtonStyle())
    .contextMenu { DeviceActionsMenu(isFavorite: isFavorite, actions: actions) }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(DeviceStatusLine.accessibilityLabel(
      device: device, reachability: reachability, isFavorite: isFavorite, snapshotDate: nil
    ))
    .accessibilityHint("Tap to connect. Touch and hold for more actions.")
    .accessibilityActions { DeviceAccessibilityActions(isFavorite: isFavorite, actions: actions) }
    // A sibling of the row's button, so a tap here opens the menu instead of connecting.
    .overlay(alignment: .trailing) {
      Menu {
        DeviceActionsMenu(isFavorite: isFavorite, actions: actions)
      } label: {
        Image(systemName: "ellipsis")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.secondary)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .accessibilityLabel("More actions for \(device.name)")
      .padding(.trailing, 4)
    }
    .animation(.bouncy, value: isFavorite)
  }
}

private struct DeviceListRowButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(Color.primary.opacity(configuration.isPressed ? 0.06 : 0))
      .animation(.smooth(duration: 0.15), value: configuration.isPressed)
  }
}

// MARK: - Shared with the snapshot cards

/// What a device's card or row can do.
struct DeviceActions {
  var onConnect: (ConnectMode) -> Void
  var onToggleFavorite: () -> Void
  var onCustomise: () -> Void
  var onEdit: () -> Void
  var onDelete: () -> Void
}

/// The ••• and touch-and-hold menu for a device.
struct DeviceActionsMenu: View {
  let isFavorite: Bool
  let actions: DeviceActions

  var body: some View {
    Section {
      ForEach(ConnectMode.allCases) { mode in
        Button(mode.title, systemImage: mode.systemImage) { actions.onConnect(mode) }
      }
    }
    Section {
      Button(
        isFavorite ? "Remove from Favorites" : "Add to Favorites",
        systemImage: isFavorite ? "star.slash" : "star",
        action: actions.onToggleFavorite
      )
      Button("Rename & Icon", systemImage: "paintbrush", action: actions.onCustomise)
      Button("Edit Connection", systemImage: "slider.horizontal.3", action: actions.onEdit)
    }
    Section {
      Button("Remove Device", systemImage: "trash", role: .destructive, action: actions.onDelete)
    }
  }
}

/// The same actions for VoiceOver's actions rotor.
struct DeviceAccessibilityActions: View {
  let isFavorite: Bool
  let actions: DeviceActions

  var body: some View {
    ForEach(ConnectMode.allCases.dropFirst()) { mode in
      Button(mode.title) { actions.onConnect(mode) }
    }
    Button(isFavorite ? "Remove from Favorites" : "Add to Favorites", action: actions.onToggleFavorite)
    Button("Rename & Icon", action: actions.onCustomise)
    Button("Edit Connection", action: actions.onEdit)
  }
}

/// The short status line under a device's name.
enum DeviceStatusLine {
  /// Status, then when the picture is from or when it was last used, or how
  /// it connects. `includesConnection` adds the connection type when there's room.
  static func text(
    device: KVMDevice,
    reachability: DeviceReachability,
    snapshotDate: Date?,
    lastUsed: Date?,
    includesConnection: Bool = false
  ) -> String {
    var parts: [String] = []
    if reachability != .unknown {
      parts.append(reachability.label)
    }
    // Short units ("5 min. ago") so the line fits beside a narrow card.
    let style = Date.RelativeFormatStyle(presentation: .named, unitsStyle: .abbreviated)
    if let date = snapshotDate ?? lastUsed {
      if includesConnection { parts.append(device.connectionType.displayName) }
      parts.append(date.formatted(style))
    } else {
      parts.append(device.connectionType.displayName)
    }
    return parts.joined(separator: " · ")
  }

  static func accessibilityLabel(
    device: KVMDevice,
    reachability: DeviceReachability,
    isFavorite: Bool,
    snapshotDate: Date?
  ) -> String {
    var parts = [device.name, reachability.label, device.connectionType.displayName]
    if isFavorite { parts.append("Favorite") }
    if let snapshotDate {
      parts.append("Snapshot \(snapshotDate.formatted(.relative(presentation: .named))), not live")
    }
    return parts.joined(separator: ", ")
  }
}
