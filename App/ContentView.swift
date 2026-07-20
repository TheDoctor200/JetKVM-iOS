import SwiftUI

struct ContentView: View {
  @State private var store = DeviceStore()
  @State private var themeStore = ThemeStore()
  @State private var showAddDevice = false
  @State private var showSettings = false
  @State private var activeSession: KVMSession?
  @State private var navigateToSession = false

  var theme: AppTheme { themeStore.current }

  var body: some View {
    NavigationStack {
      ZStack {
        // Background gradient
        LinearGradient(colors: theme.gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)
          .ignoresSafeArea()

        ScrollView {
          VStack(spacing: 24) {
            if store.devices.isEmpty {
              emptyState
            } else {
              deviceGrid
            }
          }
          .padding(.horizontal, 16)
          .padding(.top, 8)
          .padding(.bottom, 32)
        }
      }
      .navigationTitle("JetKVM")
      .toolbarBackground(.clear, for: .navigationBar)
      .toolbarColorScheme(theme.isDark ? .dark : .light, for: .navigationBar)
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button("Add Device", systemImage: "plus.circle.fill") {
            showAddDevice = true
          }
          .tint(theme.accent)
        }
        ToolbarItem(placement: .cancellationAction) {
          Button("Settings", systemImage: "gearshape") {
            showSettings = true
          }
          .tint(theme.accent)
        }
      }
      .navigationDestination(isPresented: $navigateToSession) {
        if let session = activeSession {
          KVMSessionView(session: session)
            .environment(\.theme, theme)
        }
      }
    }
    .preferredColorScheme(theme.preferredColorScheme)
    .tint(theme.accent)
    .sheet(isPresented: $showAddDevice) {
      AddDeviceView(store: store)
        .environment(\.theme, theme)
        .tint(theme.accent)
    }
    .sheet(isPresented: $showSettings) {
      AppSettingsView(themeStore: themeStore)
        .tint(theme.accent)
    }
    .environment(\.theme, theme)
  }

  // MARK: - Empty State

  private var emptyState: some View {
    VStack(spacing: 32) {
      Spacer(minLength: 60)

      // Animated display icon
      ZStack {
        Circle()
          .fill(theme.accent.opacity(0.15))
          .frame(width: 140, height: 140)
        Circle()
          .fill(theme.accent.opacity(0.08))
          .frame(width: 180, height: 180)
        Image(systemName: "display")
          .font(.system(size: 64, weight: .thin))
          .foregroundStyle(theme.accent)
      }

      VStack(spacing: 10) {
        Text("No KVM Devices")
          .font(.title2.weight(.bold))
          .foregroundStyle(.primary)
        Text("Scan your local network to discover a JetKVM, add one manually, or sign in to JetKVM Cloud.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .lineSpacing(3)
      }
      .padding(.horizontal, 8)

      VStack(spacing: 12) {
        Button {
          showAddDevice = true
        } label: {
          Label("Add KVM Device", systemImage: "plus")
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(theme.accent)

        HStack(spacing: 20) {
          featureHint(icon: "wifi", label: "Local")
          featureHint(icon: "cloud", label: "Cloud")
          featureHint(icon: "network.badge.shield.half.filled", label: "Tailscale")
        }
        .padding(.top, 4)
      }
    }
    .padding()
    .frame(maxWidth: .infinity)
  }

  private func featureHint(icon: String, label: String) -> some View {
    VStack(spacing: 4) {
      Image(systemName: icon)
        .font(.title3)
        .foregroundStyle(theme.accent.opacity(0.8))
      Text(label)
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }

  // MARK: - Device Grid

  @ViewBuilder
  private var deviceGrid: some View {
    if !store.localDevices.isEmpty {
      deviceSection(title: "Local Network", icon: "wifi", devices: store.localDevices)
    }
    if !store.cloudDevices.isEmpty {
      deviceSection(title: "Cloud", icon: "cloud", devices: store.cloudDevices)
    }
    if !store.tailscaleDevices.isEmpty {
      deviceSection(title: "Tailscale", icon: "network.badge.shield.half.filled", devices: store.tailscaleDevices)
    }
  }

  @ViewBuilder
  private func deviceSection(title: String, icon: String, devices: [KVMDevice]) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Image(systemName: icon)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(theme.accent)
        Text(title)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.secondary)
        Spacer()
        Text("\(devices.count)")
          .font(.caption.weight(.medium))
          .foregroundStyle(.secondary)
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(.secondary.opacity(0.15), in: Capsule())
      }

      VStack(spacing: 10) {
        ForEach(devices) { device in
          DeviceCardView(device: device, theme: theme) {
            startSession(device: device)
          } onDelete: {
            store.remove(device)
          }
        }
      }
    }
  }

  private func startSession(device: KVMDevice) {
    activeSession = KVMSession(device: device)
    navigateToSession = true
  }
}

// MARK: - Device Card

struct DeviceCardView: View {
  let device: KVMDevice
  let theme: AppTheme
  let onTap: () -> Void
  let onDelete: () -> Void

  @State private var isPressing = false
  @State private var pulseAnimation = false

  var body: some View {
    Button(action: onTap) {
      HStack(spacing: 16) {
        // Icon with gradient background
        ZStack {
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(LinearGradient(
              colors: [theme.accent.opacity(0.3), theme.secondaryAccent.opacity(0.15)],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            ))
            .frame(width: 56, height: 56)

          Image(systemName: "display")
            .font(.title2)
            .foregroundStyle(theme.accent)
        }

        VStack(alignment: .leading, spacing: 4) {
          Text(device.name)
            .font(.headline)
            .foregroundStyle(.primary)
            .lineLimit(1)

          Text(device.connectionType == .cloud
               ? "cloud.jetkvm.com"
               : "\(device.host):\(device.port)")
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospaced()
            .lineLimit(1)

          // Connection type badge
          Label(device.connectionType.displayName, systemImage: device.connectionType.systemImage)
            .font(.caption2.weight(.medium))
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(theme.accent.opacity(0.12), in: Capsule())
        }

        Spacer()

        // Pulse + chevron
        ZStack {
          Circle()
            .fill(theme.accent.opacity(0.15))
            .frame(width: 32, height: 32)
            .scaleEffect(pulseAnimation ? 1.3 : 1.0)
            .opacity(pulseAnimation ? 0 : 0.8)

          Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(theme.accent.opacity(0.7))
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 14)
      .background(
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .fill(theme.cardBackground)
          .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
              .stroke(theme.accent.opacity(isPressing ? 0.5 : 0.12), lineWidth: 1)
          )
      )
      .scaleEffect(isPressing ? 0.97 : 1.0)
    }
    .buttonStyle(.plain)
    .onLongPressGesture(minimumDuration: 0, maximumDistance: .infinity) {
    } onPressingChanged: { pressing in
      withAnimation(.snappy(duration: 0.15)) { isPressing = pressing }
    }
    .contextMenu {
      Button("Connect") { onTap() }
      Divider()
      Button("Delete", systemImage: "trash", role: .destructive) { onDelete() }
    }
    .onAppear {
      withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: false).delay(Double.random(in: 0...1.5))) {
        pulseAnimation = true
      }
    }
  }
}
