import SwiftUI

struct ContentView: View {
  @State private var store = DeviceStore()
  @State private var themeStore = ThemeStore()
  @State private var showAddDevice = false
  @State private var showSettings = false
  @State private var activeSession: KVMSession?
  @State private var navigateToSession = false
  @Environment(\.colorScheme) private var systemScheme
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  var effectiveScheme: ColorScheme {
    themeStore.colorMode.colorScheme ?? systemScheme
  }

  var theme: AppTheme { themeStore.current }

  var isRegularWidth: Bool { horizontalSizeClass == .regular }

  var body: some View {
    Group {
      if isRegularWidth {
        regularWidthRoot
      } else {
        compactRoot
      }
    }
    .preferredColorScheme(themeStore.colorMode.colorScheme)
    .tint(theme.accent)
    .sheet(isPresented: $showAddDevice) {
      AddDeviceView(store: store)
        .environment(\.theme, theme)
        .tint(theme.accent)
        .preferredColorScheme(themeStore.colorMode.colorScheme)
    }
    .sheet(isPresented: $showSettings) {
      AppSettingsView(themeStore: themeStore)
        .tint(theme.accent)
        .preferredColorScheme(themeStore.colorMode.colorScheme)
    }
    .environment(\.theme, theme)
    .environment(\.colorMode, themeStore.colorMode)
  }

  private var homeContent: some View {
    ZStack {
      LinearGradient(
        colors: theme.gradientColors(for: effectiveScheme),
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )
      .ignoresSafeArea()

      ScrollView {
        VStack(spacing: 0) {
          heroSection
          deviceListSection
        }
        .padding(.bottom, 40)
      }
      .frame(maxWidth: isRegularWidth ? 900 : .infinity)
    }
  }

  private var compactRoot: some View {
    NavigationStack {
      homeContent
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.clear, for: .navigationBar)
        .toolbarColorScheme(effectiveScheme == .dark ? .dark : .light, for: .navigationBar)
        .toolbar { appToolbar }
        .navigationDestination(isPresented: $navigateToSession) {
          if let session = activeSession {
            KVMSessionView(session: session)
              .environment(\.theme, theme)
              .environment(\.colorMode, themeStore.colorMode)
          }
        }
    }
  }

  private var regularWidthRoot: some View {
    NavigationSplitView {
      iPadSidebar
        .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 420)
    } detail: {
      iPadDetail
    }
    .navigationSplitViewStyle(.balanced)
    .toolbar { appToolbar }
  }

  private var iPadSidebar: some View {
    List {
      if store.devices.isEmpty {
        Text("No devices yet")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
      if !store.localDevices.isEmpty {
        iPadSection(title: "Local Network", icon: "wifi", devices: store.localDevices)
      }
      if !store.cloudDevices.isEmpty {
        iPadSection(title: "Cloud", icon: "cloud", devices: store.cloudDevices)
      }
      if !store.tailscaleDevices.isEmpty {
        iPadSection(title: "Tailscale", icon: "network.badge.shield.half.filled", devices: store.tailscaleDevices)
      }
    }
    .listStyle(.sidebar)
    .navigationTitle("JetKVM")
  }

  @ViewBuilder
  private func iPadSection(title: String, icon: String, devices: [KVMDevice]) -> some View {
    Section {
      ForEach(devices) { device in
        Button {
          startSession(device: device)
        } label: {
          iPadDeviceRow(device: device)
        }
        .buttonStyle(.plain)
        .swipeActions {
          Button("Delete", systemImage: "trash", role: .destructive) {
            removeDevice(device)
          }
        }
      }
    } header: {
      Label(title, systemImage: icon)
    }
  }

  private func iPadDeviceRow(device: KVMDevice) -> some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text(device.name)
          .font(.headline)
          .lineLimit(1)
        Text(device.connectionType == .cloud ? "cloud.jetkvm.com" : "\(device.host):\(device.port)")
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer()
      if activeSession?.device.id == device.id {
        Image(systemName: "checkmark.circle.fill")
          .foregroundStyle(theme.accent)
      }
    }
    .padding(.vertical, 2)
  }

  @ViewBuilder
  private var iPadDetail: some View {
    if let session = activeSession {
      KVMSessionView(session: session)
        .environment(\.theme, theme)
        .environment(\.colorMode, themeStore.colorMode)
    } else {
      ContentUnavailableView(
        "Select a Device",
        systemImage: "desktopcomputer",
        description: Text("Choose a JetKVM device from the sidebar to start a session.")
      )
      .background {
        LinearGradient(
          colors: theme.gradientColors(for: effectiveScheme),
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
      }
    }
  }

  @ToolbarContentBuilder
  private var appToolbar: some ToolbarContent {
    ToolbarItem(placement: .principal) {
      Image("JetKVMLogo")
        .resizable()
        .scaledToFit()
        .frame(height: 22)
        .colorMultiply(effectiveScheme == .dark ? .white : .primary)
    }
    ToolbarItem(placement: .primaryAction) {
      Button("Add Device", systemImage: "plus.circle.fill") { showAddDevice = true }
        .tint(theme.accent)
    }
    ToolbarItem(placement: .cancellationAction) {
      Button("Settings", systemImage: "gearshape") { showSettings = true }
        .tint(theme.accent)
    }
  }

  // MARK: - Hero Section

  private var heroSection: some View {
    VStack(spacing: 0) {
      DeviceHeroView(theme: theme, colorScheme: effectiveScheme)
        .frame(height: store.devices.isEmpty ? 360 : 240)
        .clipped()

      if store.devices.isEmpty {
        emptyCallToAction
          .padding(.top, 8)
      }
    }
  }

  private var emptyCallToAction: some View {
    VStack(spacing: 16) {
      VStack(spacing: 6) {
        Text("No KVM Devices Yet")
          .font(.title3.weight(.bold))
        Text("Scan your local network, add a device manually, or sign in to JetKVM Cloud.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .padding(.horizontal, 32)
      }

      HStack(spacing: 12) {
        Button {
          showAddDevice = true
        } label: {
          Label("Add Device", systemImage: "plus")
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
      }
      .padding(.horizontal, 24)

      HStack(spacing: 24) {
        connectionChip(icon: "wifi", label: "Local Network")
        connectionChip(icon: "cloud", label: "Cloud")
        connectionChip(icon: "network.badge.shield.half.filled", label: "Tailscale")
      }
      .padding(.top, 4)
    }
    .padding(.vertical, 20)
  }

  private func connectionChip(icon: String, label: String) -> some View {
    VStack(spacing: 5) {
      Image(systemName: icon)
        .font(.callout)
        .foregroundStyle(theme.accent)
      Text(label)
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
  }

  // MARK: - Device List

  @ViewBuilder
  private var deviceListSection: some View {
    if !store.devices.isEmpty {
      VStack(spacing: 20) {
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
      .padding(.horizontal, 16)
      .padding(.top, 20)
    }
  }

  @ViewBuilder
  private func deviceSection(title: String, icon: String, devices: [KVMDevice]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Image(systemName: icon)
          .font(.caption.weight(.bold))
          .foregroundStyle(theme.accent)
        Text(title.uppercased())
          .font(.caption.weight(.bold))
          .foregroundStyle(.secondary)
          .kerning(0.5)
        Spacer()
        Text("\(devices.count)")
          .font(.caption2.weight(.semibold))
          .foregroundStyle(.secondary)
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(.secondary.opacity(0.12), in: Capsule())
      }
      .padding(.horizontal, 4)

      VStack(spacing: 8) {
        ForEach(devices) { device in
          DeviceCardView(
            device: device,
            theme: theme,
            colorScheme: effectiveScheme
          ) {
            startSession(device: device)
          } onDelete: {
            removeDevice(device)
          }
        }
      }
    }
  }

  private func startSession(device: KVMDevice) {
    activeSession = KVMSession(device: device)
    navigateToSession = !isRegularWidth
  }

  private func removeDevice(_ device: KVMDevice) {
    if activeSession?.device.id == device.id {
      activeSession = nil
    }
    store.remove(device)
  }
}

// MARK: - Hero Device View

struct DeviceHeroView: View {
  let theme: AppTheme
  let colorScheme: ColorScheme

  @State private var floatOffset: CGFloat = 0
  @State private var glowOpacity: Double = 0.4
  @State private var rotationAngle: Double = 0
  @State private var appeared = false

  var body: some View {
    ZStack {
      // Radial glow behind device
      RadialGradient(
        colors: [theme.accent.opacity(glowOpacity), .clear],
        center: .center,
        startRadius: 10,
        endRadius: 160
      )
      .scaleEffect(x: 2, y: 1)
      .offset(y: 20)

      // Device image with floating + slight tilt
      Image("JetKVMDevice")
        .resizable()
        .scaledToFit()
        .frame(maxWidth: 340)
        .shadow(color: theme.accent.opacity(0.25), radius: 30, x: 0, y: 20)
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.5 : 0.15), radius: 20, x: 0, y: 10)
        .offset(y: floatOffset)
        .rotation3DEffect(
          .degrees(rotationAngle),
          axis: (x: 0.1, y: 1, z: 0),
          perspective: 0.5
        )
        .scaleEffect(appeared ? 1 : 0.85)
        .opacity(appeared ? 1 : 0)

      // Reflection / shimmer bar
      LinearGradient(
        colors: [.clear, theme.accent.opacity(0.06), .clear],
        startPoint: .leading,
        endPoint: .trailing
      )
      .frame(height: 2)
      .offset(y: 60 + floatOffset)
      .blur(radius: 4)
    }
    .onAppear {
      withAnimation(.spring(duration: 0.8, bounce: 0.3)) {
        appeared = true
        rotationAngle = 2
      }
      // Floating animation
      withAnimation(
        .easeInOut(duration: 3.2)
        .repeatForever(autoreverses: true)
        .delay(0.8)
      ) {
        floatOffset = -12
      }
      // Glow pulse
      withAnimation(
        .easeInOut(duration: 2.5)
        .repeatForever(autoreverses: true)
        .delay(0.5)
      ) {
        glowOpacity = 0.65
      }
      // Subtle rock
      withAnimation(
        .easeInOut(duration: 5)
        .repeatForever(autoreverses: true)
        .delay(1)
      ) {
        rotationAngle = -2
      }
    }
  }
}

// MARK: - Device Card

struct DeviceCardView: View {
  let device: KVMDevice
  let theme: AppTheme
  let colorScheme: ColorScheme
  let onTap: () -> Void
  let onDelete: () -> Void

  @State private var isPressing = false
  @State private var appeared = false

  var body: some View {
    Button(action: onTap) {
      HStack(spacing: 14) {
        // Icon
        ZStack {
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(
              LinearGradient(
                colors: [theme.accent.opacity(0.25), theme.secondaryAccent.opacity(0.12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
              )
            )
            .frame(width: 52, height: 52)

          Image("JetKVMDevice")
            .resizable()
            .scaledToFill()
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .saturation(0.6)
            .overlay(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(theme.accent.opacity(0.25))
            )
        }

        VStack(alignment: .leading, spacing: 3) {
          Text(device.name)
            .font(.headline)
            .foregroundStyle(.primary)
            .lineLimit(1)
          Text(
            device.connectionType == .cloud
              ? "cloud.jetkvm.com"
              : "\(device.host):\(device.port)"
          )
          .font(.caption)
          .foregroundStyle(.secondary)
          .monospaced()
          .lineLimit(1)
          Label(device.connectionType.displayName, systemImage: device.connectionType.systemImage)
            .font(.caption2.weight(.medium))
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(theme.accent.opacity(0.12), in: Capsule())
        }

        Spacer()

        Image(systemName: "chevron.right")
          .font(.caption.weight(.semibold))
          .foregroundStyle(theme.accent.opacity(0.6))
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 12)
      .background(
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .fill(theme.cardBackground(for: colorScheme))
          .shadow(
            color: colorScheme == .dark
              ? theme.accent.opacity(0.08)
              : .black.opacity(0.06),
            radius: 8, x: 0, y: 4
          )
          .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
              .stroke(
                theme.accent.opacity(isPressing ? 0.5 : 0.1),
                lineWidth: 1
              )
          )
      )
      .scaleEffect(isPressing ? 0.97 : 1)
      .opacity(appeared ? 1 : 0)
      .offset(y: appeared ? 0 : 12)
    }
    .buttonStyle(.plain)
    .onLongPressGesture(minimumDuration: 0, maximumDistance: .infinity) {
    } onPressingChanged: { p in
      withAnimation(.snappy(duration: 0.15)) { isPressing = p }
    }
    .contextMenu {
      Button("Connect") { onTap() }
      Divider()
      Button("Delete", systemImage: "trash", role: .destructive) { onDelete() }
    }
    .onAppear {
      withAnimation(.spring(duration: 0.5, bounce: 0.2).delay(0.1)) {
        appeared = true
      }
    }
  }
}
