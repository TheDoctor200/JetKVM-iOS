import SwiftUI

/// JetKVMs found on this network that aren't saved yet, below the saved
/// devices. Searching starts the first time you ask for it, and runs by itself
/// each launch after that.
struct NearbyDevicesSection: View {
  let discovery: DeviceDiscovery
  /// Hosts already in the device list, which aren't shown again here.
  let savedHosts: Set<String>
  let theme: AppTheme
  let colorScheme: ColorScheme
  let onConnect: (DiscoveredDevice) -> Void
  let onSave: (DiscoveredDevice) -> Void

  @AppStorage("jetkvm_nearby_enabled") private var isEnabled = false

  private var newDevices: [DiscoveredDevice] {
    discovery.results.filter { !savedHosts.contains($0.host.lowercased()) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      header
      if isEnabled {
        if newDevices.isEmpty {
          emptyRow
        } else {
          VStack(spacing: 8) {
            ForEach(newDevices) { device in
              row(for: device)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
          }
          .animation(.smooth, value: newDevices)
        }
      } else {
        startCard
      }
    }
    .task(id: isEnabled) {
      if isEnabled, !discovery.isScanning, discovery.results.isEmpty { discovery.start() }
    }
  }

  private var header: some View {
    HStack(spacing: 8) {
      Image(systemName: "antenna.radiowaves.left.and.right")
        .font(.caption.weight(.bold))
        .foregroundStyle(theme.controlTint(for: colorScheme))
      Text(isEnabled && !newDevices.isEmpty ? "NEARBY · \(newDevices.count)" : "NEARBY")
        .font(.caption.weight(.bold))
        .foregroundStyle(.secondary)
        .kerning(0.5)
        .contentTransition(.numericText())
      Spacer()
      if isEnabled {
        if discovery.isScanning {
          HStack(spacing: 6) {
            ProgressView()
              .controlSize(.mini)
            Text("Searching")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          .accessibilityElement(children: .combine)
        } else {
          Button("Search Again", systemImage: "arrow.clockwise") { discovery.start() }
            .labelStyle(.iconOnly)
            .font(.caption.weight(.semibold))
        }
      }
    }
    .padding(.horizontal, 4)
  }

  private var startCard: some View {
    HStack(spacing: 14) {
      Image(systemName: "dot.radiowaves.left.and.right")
        .font(.title3)
        .foregroundStyle(theme.controlTint(for: colorScheme))
        .frame(width: 40, height: 40)
        .background(theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
      VStack(alignment: .leading, spacing: 2) {
        Text("Find Nearby JetKVMs")
          .font(.subheadline.weight(.semibold))
        Text("Automatically find JetKVMs on this network.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      Spacer(minLength: 8)
      Button("Search") {
        withAnimation(.smooth) { isEnabled = true }
      }
      .buttonStyle(.borderedProminent)
      .buttonBorderShape(.capsule)
      .controlSize(.small)
    }
    .padding(12)
    .background(ThemedCardBackground(theme: theme, colorScheme: colorScheme))
  }

  private var emptyRow: some View {
    Text(discovery.isScanning ? "Looking for JetKVMs on this network…" : "No new JetKVMs found on this network.")
      .font(.footnote)
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(12)
      .background(ThemedCardBackground(theme: theme, colorScheme: colorScheme))
  }

  private func row(for device: DiscoveredDevice) -> some View {
    HStack(spacing: 12) {
      Button {
        onConnect(device)
      } label: {
        HStack(spacing: 12) {
          Image(systemName: "server.rack")
            .font(.body.weight(.semibold))
            .foregroundStyle(theme.controlTint(for: colorScheme))
            .frame(width: 40, height: 40)
            .background(theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
          VStack(alignment: .leading, spacing: 2) {
            Text(device.host)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(.primary)
              .lineLimit(1)
            Text(device.isSetup ? "Local network" : "Local network · Needs setup")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Connect to \(device.host)")

      Button("Save") { onSave(device) }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .accessibilityLabel("Save \(device.host) to My Devices")
    }
    .padding(10)
    .background(ThemedCardBackground(theme: theme, colorScheme: colorScheme))
  }
}
