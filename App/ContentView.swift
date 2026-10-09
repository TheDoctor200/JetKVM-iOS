import SwiftUI

struct ContentView: View {
  @State private var store = DeviceStore()
  @State private var themeStore = ThemeStore()
  @State private var reachability = ReachabilityMonitor()
  @State private var showAddDevice = false
  @State private var showSettings = false
  @State private var deviceToEdit: KVMDevice?
  @State private var deviceToCustomise: KVMDevice?
  @State private var deviceToDelete: KVMDevice?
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
    .tint(theme.controlTint(for: effectiveScheme))
    .sheet(isPresented: $showAddDevice) {
      AddDeviceView(store: store)
        .environment(\.theme, theme)
        .tint(theme.controlTint(for: effectiveScheme))
        .preferredColorScheme(themeStore.colorMode.colorScheme)
    }
    .sheet(isPresented: $showSettings) {
      AppSettingsView(themeStore: themeStore)
        .tint(theme.controlTint(for: effectiveScheme))
        .preferredColorScheme(themeStore.colorMode.colorScheme)
    }
    .sheet(item: $deviceToCustomise) { device in
      DeviceCustomiseView(device: device, store: store)
        .environment(\.theme, theme)
        .tint(theme.controlTint(for: effectiveScheme))
        .preferredColorScheme(themeStore.colorMode.colorScheme)
    }
    .sheet(item: $deviceToEdit) { device in
      DeviceEditorView(device: device, store: store)
        .environment(\.theme, theme)
        .tint(theme.controlTint(for: effectiveScheme))
        .preferredColorScheme(themeStore.colorMode.colorScheme)
    }
    // Removing a device also forgets its saved password, and there is no undo,
    // so confirm before doing it.
    .confirmationDialog(
      "Remove \(deviceToDelete?.name ?? "device")?",
      isPresented: Binding { deviceToDelete != nil } set: { if !$0 { deviceToDelete = nil } },
      titleVisibility: .visible,
      presenting: deviceToDelete
    ) { device in
      Button("Remove Device", role: .destructive) { removeDevice(device) }
    } message: { _ in
      // Deliberately avoids the word "device" for the phone: it already means
      // the JetKVM everywhere else in this screen.
      Text("Its saved password is forgotten too. The JetKVM itself is not changed, and you can add it again later.")
    }
    .environment(\.theme, theme)
    .environment(\.colorMode, themeStore.colorMode)
    .task { reachability.refresh(devices: store.devices) }
    .onChange(of: store.devices.count) { _, _ in
      reachability.refresh(devices: store.devices)
    }
  }

  private var homeContent: some View {
    ZStack {
      // The hero used to paint its own backdrop over a flat page fill, which left
      // a hard horizontal seam where the two met. One wash behind everything
      // means the device sits in the same light as the list below it.
      ThemeBackdrop(theme: theme, colorScheme: effectiveScheme, intensity: 0.9)
        .ignoresSafeArea()

      ScrollView {
        VStack(spacing: 0) {
          heroSection
          deviceListSection
        }
        .padding(.bottom, 40)
      }
      .refreshable { reachability.refresh(devices: store.devices) }
      .frame(maxWidth: isRegularWidth ? 900 : .infinity)
    }
  }

  private var compactRoot: some View {
    NavigationStack {
      homeContent
        .navigationBarTitleDisplayMode(.inline)
        // `.clear` only sets the bar's fill style; the bar still lays down its
        // own background treatment, which shows as a seam across the wash just
        // under the toolbar. Hiding it lets the backdrop run unbroken from the
        // status bar down past the device.
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(effectiveScheme == .dark ? .dark : .light, for: .navigationBar)
        .toolbar { appToolbar }
        .navigationDestination(isPresented: $navigateToSession) {
          if let session = activeSession {
            KVMSessionView(session: session)
              // A new device means a new session object, so give it a new identity
              // instead of reusing the previous session's state.
              .id(session.device.id)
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
        // The toolbar has to live on the sidebar's own navigation bar; attached to
        // the split view itself it has no bar to render into and disappears.
        .toolbar { sidebarToolbar }
    } detail: {
      iPadDetail
    }
    .navigationSplitViewStyle(.balanced)
  }

  private var iPadSidebar: some View {
    List {
      if store.devices.isEmpty {
        Button("Add your first JetKVM", systemImage: "plus.circle.fill") {
          showAddDevice = true
        }
        .font(.subheadline)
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
          Button("Remove", systemImage: "trash", role: .destructive) {
            deviceToDelete = device
          }
          Button("Rename & Icon", systemImage: "paintbrush") {
            deviceToCustomise = device
          }
        }
        .contextMenu {
          Button("Rename & Icon", systemImage: "paintbrush") { deviceToCustomise = device }
          Button("Edit Connection", systemImage: "slider.horizontal.3") { deviceToEdit = device }
          Divider()
          Button("Remove Device", systemImage: "trash", role: .destructive) { deviceToDelete = device }
        }
      }
    } header: {
      Label(title, systemImage: icon)
    }
  }

  private func iPadDeviceRow(device: KVMDevice) -> some View {
    HStack(spacing: 10) {
      ReachabilityBadge(reachability: reachability.status(for: device), showsLabel: false)
      VStack(alignment: .leading, spacing: 2) {
        Text(device.name)
          .font(.headline)
          .lineLimit(1)
        if !device.subtitle.isEmpty {
          Text(device.subtitle)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
      Spacer()
      if activeSession?.device.id == device.id {
        Image(systemName: "checkmark.circle.fill")
          .foregroundStyle(theme.controlTint(for: effectiveScheme))
      }
    }
    .padding(.vertical, 2)
  }

  @ViewBuilder
  private var iPadDetail: some View {
    if let session = activeSession {
      KVMSessionView(session: session)
        .id(session.device.id)
        .environment(\.theme, theme)
        .environment(\.colorMode, themeStore.colorMode)
    } else {
      ContentUnavailableView(
        "Select a Device",
        systemImage: "desktopcomputer",
        description: Text("Choose a JetKVM device from the sidebar to start a session.")
      )
      .background {
        ThemeBackdrop(theme: theme, colorScheme: effectiveScheme, intensity: 0.8)
          .ignoresSafeArea()
      }
    }
  }

  @ToolbarContentBuilder
  private var appToolbar: some ToolbarContent {
    ToolbarItem(placement: .principal) {
      Text("JetKVM")
        .font(.headline.weight(.semibold))
    }
    sidebarToolbar
  }

  @ToolbarContentBuilder
  private var sidebarToolbar: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      Button("Add Device", systemImage: "plus") { showAddDevice = true }
        .tint(theme.controlTint(for: effectiveScheme))
    }
    ToolbarItem(placement: .cancellationAction) {
      Button("Settings", systemImage: "gearshape") { showSettings = true }
        .tint(theme.controlTint(for: effectiveScheme))
    }
  }

  // MARK: - Hero Section

  /// The hero is the whole screen when there is nothing else on it, and a header
  /// once there is. Both cases scale with the width class so the device neither
  /// swamps a small phone nor floats in an iPad's whitespace.
  private var heroHeight: CGFloat {
    if store.devices.isEmpty {
      return isRegularWidth ? 360 : 290
    }
    return isRegularWidth ? 250 : 200
  }

  private var heroSection: some View {
    VStack(spacing: 0) {
      DeviceHeroView(
        theme: theme,
        colorScheme: effectiveScheme,
        maxImageWidth: isRegularWidth ? 460 : 320
      )
      .frame(height: heroHeight)
        .allowsHitTesting(false)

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
        Text("Add a device manually or sign in to JetKVM Cloud.")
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
            .background(theme.prominentFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
      }
      .padding(.horizontal, 24)

    }
    .padding(.vertical, 20)
  }

  // MARK: - Device List

  private var listHeader: some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Devices")
          .font(.largeTitle.weight(.bold))
        Text(summary)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .contentTransition(.numericText())
          .animation(.smooth, value: summary)
      }
      Spacer()
      if reachability.isRefreshing {
        LoaderCircleIcon().frame(width: 16, height: 16).foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, 4)
    .padding(.bottom, 4)
  }

  private var summary: String {
    let total = store.devices.count
    let online = store.devices.filter { reachability.status(for: $0) == .online }.count
    let devices = total == 1 ? "1 device" : "\(total) devices"
    return online > 0 ? "\(devices) · \(online) online" : devices
  }

  @ViewBuilder
  private var deviceListSection: some View {
    if !store.devices.isEmpty {
      VStack(spacing: 20) {
        listHeader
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
      .padding(.top, 8)
    }
  }

  @ViewBuilder
  private func deviceSection(title: String, icon: String, devices: [KVMDevice]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Image(systemName: icon)
          .font(.caption.weight(.bold))
          .foregroundStyle(theme.controlTint(for: effectiveScheme))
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
            colorScheme: effectiveScheme,
            reachability: reachability.status(for: device)
          ) {
            startSession(device: device)
          } onCustomise: {
            deviceToCustomise = device
          } onEdit: {
            deviceToEdit = device
          } onDelete: {
            deviceToDelete = device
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
      navigateToSession = false
    }
    deviceToDelete = nil
    withAnimation(.bouncy) { store.remove(device) }
  }
}

// MARK: - Hero Device View

struct DeviceHeroView: View {
  let theme: AppTheme
  let colorScheme: ColorScheme
  var maxImageWidth: CGFloat = 320

  var body: some View {
    Image("JetKVMDevice")
      .resizable()
      .scaledToFit()
      .frame(maxWidth: maxImageWidth)
      .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.12), radius: 18, y: 12)
      .accessibilityHidden(true)
  }
}

// MARK: - Device Card

struct DeviceCardView: View {
  let device: KVMDevice
  let theme: AppTheme
  let colorScheme: ColorScheme
  let reachability: DeviceReachability
  let onTap: () -> Void
  let onCustomise: () -> Void
  let onEdit: () -> Void
  let onDelete: () -> Void

  var body: some View {
    Button(action: onTap) {
      HStack(spacing: 14) {
        DeviceIconTile(device: device, theme: theme)

        VStack(alignment: .leading, spacing: 3) {
          Text(device.name)
            .font(.headline)
            .foregroundStyle(.primary)
            .lineLimit(1)
          if !device.subtitle.isEmpty {
            Text(device.subtitle)
              .font(.caption)
              .foregroundStyle(.secondary)
              .monospaced()
              .lineLimit(1)
          }
          // At the largest text sizes these two chips no longer fit side by
          // side, so fall back to the icon alone rather than letting the row
          // clip.
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
              connectionChip(showsLabel: true)
              ReachabilityBadge(reachability: reachability)
            }
            HStack(spacing: 8) {
              connectionChip(showsLabel: false)
              ReachabilityBadge(reachability: reachability, showsLabel: false)
            }
          }
        }

        Spacer()

        Image(systemName: "chevron.right")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.tertiary)
      }
    }
    .buttonStyle(DeviceCardButtonStyle(theme: theme, colorScheme: colorScheme))
    .contextMenu {
      Button("Connect", systemImage: "play.fill") { onTap() }
      Button("Rename & Icon", systemImage: "paintbrush") { onCustomise() }
      Button("Edit Connection", systemImage: "slider.horizontal.3") { onEdit() }
      Divider()
      Button("Remove Device", systemImage: "trash", role: .destructive) { onDelete() }
    }
  }

  @ViewBuilder
  private func connectionChip(showsLabel: Bool) -> some View {
    Group {
      if showsLabel {
        Label(device.connectionType.displayName, systemImage: device.connectionType.systemImage)
          .labelStyle(.titleAndIcon)
      } else {
        Label(device.connectionType.displayName, systemImage: device.connectionType.systemImage)
          .labelStyle(.iconOnly)
      }
    }
      .font(.caption2.weight(.medium))
      .lineLimit(1)
      .foregroundStyle(theme.controlTint(for: colorScheme))
      .padding(.horizontal, 7)
      .padding(.vertical, 2)
      .background(theme.accent.opacity(0.12), in: Capsule())
      .accessibilityLabel(device.connectionType.displayName)
  }
}

/// Card chrome plus its pressed state.
///
/// The press is read from the button's own tracking rather than a long-press
/// gesture layered on top: that gesture competed with the long press that opens
/// the context menu, and with no distance limit it never let go of the pressed
/// look once a drag turned into a scroll.
private struct DeviceCardButtonStyle: ButtonStyle {
  let theme: AppTheme
  let colorScheme: ColorScheme

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .padding(.horizontal, 14)
      .padding(.vertical, 12)
      .background(
        ThemedCardBackground(
          theme: theme,
          colorScheme: colorScheme,
          isHighlighted: configuration.isPressed
        )
      )
      .scaleEffect(configuration.isPressed ? 0.97 : 1)
      .animation(.bouncy(duration: 0.15), value: configuration.isPressed)
  }
}
