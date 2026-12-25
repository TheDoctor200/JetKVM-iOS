import SwiftUI

/// The home screen: saved devices as cards showing the last picture of each
/// screen, devices found nearby, and the way into a session.
struct ContentView: View {
  @State private var store = DeviceStore()
  @State private var library = DeviceLibrary()
  @State private var snapshotCache = ScreenSnapshotCache()
  @State private var discovery = DeviceDiscovery()
  @State private var themeStore = ThemeStore()
  @State private var preferences = AppPreferences.shared
  @State private var reachability = ReachabilityMonitor()

  private let router = AppRouter.shared

  @State private var showAddDevice = false
  @State private var showSettings = false
  @State private var deviceToEdit: DeviceDraft?
  @State private var deviceToCustomise: KVMDevice?
  @State private var deviceToDelete: KVMDevice?
  @State private var activeSession: KVMSession?
  @State private var navigateToSession = false

  @State private var showQuickConnect = false
  @State private var quickConnectAddress = ""
  @State private var quickConnectPassword = ""
  @State private var showInvalidAddress = false

  @Environment(\.colorScheme) private var systemScheme
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  private var effectiveScheme: ColorScheme {
    themeStore.colorMode.colorScheme ?? systemScheme
  }

  private var theme: AppTheme { themeStore.current }

  private var isRegularWidth: Bool { horizontalSizeClass == .regular }

  private var tint: Color { theme.controlTint(for: effectiveScheme) }

  var body: some View {
    NavigationStack {
      homeContent
        .navigationTitle("Devices")
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(effectiveScheme == .dark ? .dark : .light, for: .navigationBar)
        .toolbar { homeToolbar }
        .searchable(text: $library.searchText, prompt: "Name or address")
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
    .preferredColorScheme(themeStore.colorMode.colorScheme)
    .tint(tint)
    .sheet(isPresented: $showAddDevice) {
      AddDeviceView(store: store)
        .environment(\.theme, theme)
        .tint(tint)
        .preferredColorScheme(themeStore.colorMode.colorScheme)
    }
    .sheet(isPresented: $showSettings) {
      AppSettingsView(themeStore: themeStore)
        .tint(tint)
        .preferredColorScheme(themeStore.colorMode.colorScheme)
    }
    .sheet(item: $deviceToCustomise) { device in
      DeviceCustomiseView(device: device, store: store)
        .environment(\.theme, theme)
        .tint(tint)
        .preferredColorScheme(themeStore.colorMode.colorScheme)
    }
    .sheet(item: $deviceToEdit) { draft in
      DeviceEditorView(device: draft.device, store: store, isNew: draft.isNew)
        .environment(\.theme, theme)
        .tint(tint)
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
      Text("Its saved password and screen snapshot are deleted too. The JetKVM itself is not changed, and you can add it again later.")
    }
    .alert("Quick Connect", isPresented: $showQuickConnect) {
      TextField("192.168.1.20 or jetkvm.local", text: $quickConnectAddress)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .keyboardType(.URL)
      SecureField("Password (if set)", text: $quickConnectPassword)
      Button("Cancel", role: .cancel) {}
      Button("Connect") { quickConnect() }
        .disabled(quickConnectAddress.trimmingCharacters(in: .whitespaces).isEmpty)
    } message: {
      Text("Connect to a JetKVM by address. It won’t be saved.")
    }
    .alert("Invalid Address", isPresented: $showInvalidAddress) {
      Button("Try Again") { showQuickConnect = true }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Enter an IP address or name, such as 192.168.1.20 or jetkvm.local.")
    }
    .environment(\.theme, theme)
    .environment(\.colorMode, themeStore.colorMode)
    .task {
      if activeSession == nil { WidgetSync.appLaunched() }
      WidgetSync.syncDevices(store.devices, statuses: reachability.statuses, checkedAt: nil)
      reachability.refresh(devices: store.devices)
      snapshotCache.load(deviceIDs: store.devices.map(\.id))
      JetKVMShortcuts.updateAppShortcutParameters()
    }
    .onChange(of: store.devices.count) { _, _ in
      reachability.refresh(devices: store.devices)
    }
    .onChange(of: store.devices) { _, devices in
      WidgetSync.syncDevices(devices, statuses: reachability.statuses, checkedAt: nil)
      library.forget(deviceIDsNotIn: devices)
      snapshotCache.load(deviceIDs: devices.map(\.id))
      JetKVMShortcuts.updateAppShortcutParameters()
    }
    .onChange(of: reachability.isRefreshing) { _, refreshing in
      guard !refreshing else { return }
      WidgetSync.syncDevices(store.devices, statuses: reachability.statuses, checkedAt: .now)
    }
    .onOpenURL { url in
      guard let link = AppDeepLink(url: url) else { return }
      open(link)
    }
    .onChange(of: router.pendingLink, initial: true) { _, link in
      guard let link else { return }
      router.pendingLink = nil
      open(link)
    }
    .onReceive(NotificationCenter.default.publisher(for: .jetKVMEndSessionRequested)) { _ in
      activeSession = nil
      navigateToSession = false
    }
  }

  // MARK: - Home

  private var homeContent: some View {
    ZStack {
      ThemeBackdrop(theme: theme, colorScheme: effectiveScheme, intensity: 0.9)
        .ignoresSafeArea()

      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          if store.devices.isEmpty {
            emptyLibrary
          } else {
            myDevicesSection
          }
          NearbyDevicesSection(
            discovery: discovery,
            savedHosts: Set(store.devices.map { $0.host.lowercased() }),
            theme: theme,
            colorScheme: effectiveScheme
          ) { found in
            guard let device = KVMDevice.quickConnect(address: found.host) else { return }
            DeviceCredentials.setPassword(nil, for: device.id)
            startSession(device: device)
          } onSave: { found in
            deviceToEdit = DeviceDraft(device: KVMDevice(name: found.host, host: found.host), isNew: true)
          }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 40)
        .frame(maxWidth: isRegularWidth ? 1100 : .infinity)
        .frame(maxWidth: .infinity)
      }
      .refreshable {
        reachability.refresh(devices: store.devices)
        if !discovery.isScanning, UserDefaults.standard.bool(forKey: "jetkvm_nearby_enabled") {
          discovery.start()
        }
      }
    }
  }

  @ToolbarContentBuilder
  private var homeToolbar: some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) {
      Button("Settings", systemImage: "gearshape") { showSettings = true }
    }
    ToolbarItemGroup(placement: .topBarTrailing) {
      Menu("View Options", systemImage: "line.3.horizontal.decrease") {
        Picker("View As", selection: $preferences.libraryLayout.animation(.smooth)) {
          ForEach(LibraryLayout.allCases) { layout in
            Label(layout.title, systemImage: layout.systemImage).tag(layout)
          }
        }
        .pickerStyle(.inline)
        Picker("Show", selection: $library.filter.animation(.smooth)) {
          ForEach(LibraryFilter.allCases) { filter in
            Text(filter.title).tag(filter)
          }
        }
        Picker("Sort By", selection: $library.sort.animation(.smooth)) {
          ForEach(LibrarySort.allCases) { sort in
            Text(sort.title).tag(sort)
          }
        }
        .pickerStyle(.menu)
      }
      .menuActionDismissBehavior(.disabled)
      Menu("Add", systemImage: "plus") {
        Button("Add Device", systemImage: "plus.rectangle.on.rectangle") { showAddDevice = true }
        Button("Quick Connect", systemImage: "bolt") { beginQuickConnect() }
      }
    }
  }

  // MARK: My Devices

  private var visibleDevices: [KVMDevice] {
    library.visibleDevices(from: store.devices)
  }

  private var columns: [GridItem] {
    [GridItem(.adaptive(minimum: isRegularWidth ? 220 : 150, maximum: 360), spacing: 12, alignment: .top)]
  }

  private var myDevicesSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      sectionHeader

      if !library.favoriteIDs.isEmpty || library.filter == .favorites {
        Picker("Show", selection: $library.filter.animation(.smooth)) {
          ForEach(LibraryFilter.allCases) { filter in
            Text(filter.title).tag(filter)
          }
        }
        .pickerStyle(.segmented)
      }

      if visibleDevices.isEmpty {
        noResults
      } else {
        switch preferences.libraryLayout {
        case .snapshots:
          LazyVGrid(columns: columns, spacing: 12) {
            ForEach(visibleDevices) { device in
              card(for: device)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
          }
          .animation(.smooth, value: visibleDevices.map(\.id))
          .transition(.opacity)
        case .iconList:
          iconList
            .transition(.opacity)
        }
      }
    }
  }

  private var sectionHeader: some View {
    HStack(spacing: 8) {
      Image(systemName: "rectangle.stack")
        .font(.caption.weight(.bold))
        .foregroundStyle(tint)
      Text("MY DEVICES")
        .font(.caption.weight(.bold))
        .foregroundStyle(.secondary)
        .kerning(0.5)
      Spacer()
      Text(summary)
        .font(.caption)
        .foregroundStyle(.secondary)
        .contentTransition(.numericText())
        .animation(.smooth, value: summary)
      if reachability.isRefreshing {
        LoaderCircleIcon().frame(width: 12, height: 12).foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, 4)
  }

  private var summary: String {
    let total = store.devices.count
    let online = store.devices.filter { reachability.status(for: $0) == .online }.count
    return online > 0 ? "\(online) of \(total) online" : (total == 1 ? "1 device" : "\(total) devices")
  }

  private func card(for device: KVMDevice) -> some View {
    DeviceSnapshotCard(
      device: device,
      snapshot: snapshotCache.snapshot(for: device.id),
      reachability: reachability.status(for: device),
      lastUsed: library.lastUsed(device),
      isFavorite: library.isFavorite(device),
      theme: theme,
      colorScheme: effectiveScheme,
      actions: actions(for: device)
    )
  }

  /// Every device in one grouped card of rows, like Settings; two columns of
  /// them when there's room.
  private var iconList: some View {
    let devices = visibleDevices
    let columnCount = isRegularWidth && devices.count > 1 ? 2 : 1
    let perColumn = Int((Double(devices.count) / Double(columnCount)).rounded(.up))
    let groups = stride(from: 0, to: devices.count, by: max(perColumn, 1)).map {
      Array(devices[$0..<min($0 + perColumn, devices.count)])
    }

    return HStack(alignment: .top, spacing: 12) {
      ForEach(groups.indices, id: \.self) { index in
        VStack(spacing: 0) {
          ForEach(groups[index]) { device in
            if device.id != groups[index].first?.id {
              Divider().padding(.leading, 68)
            }
            DeviceListRow(
              device: device,
              reachability: reachability.status(for: device),
              lastUsed: library.lastUsed(device),
              isFavorite: library.isFavorite(device),
              theme: theme,
              actions: actions(for: device)
            )
            .transition(.opacity)
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .background {
          ThemedCardBackground(theme: theme, colorScheme: effectiveScheme, cornerRadius: 20)
        }
      }
    }
    .animation(.smooth, value: devices.map(\.id))
  }

  private func actions(for device: KVMDevice) -> DeviceActions {
    DeviceActions { mode in
      startSession(device: device, mode: mode)
    } onToggleFavorite: {
      withAnimation(.smooth) { library.toggleFavorite(device) }
    } onCustomise: {
      deviceToCustomise = device
    } onEdit: {
      deviceToEdit = DeviceDraft(device: device, isNew: false)
    } onDelete: {
      deviceToDelete = device
    }
  }

  private var noResults: some View {
    ContentUnavailableView {
      Label(
        library.filter == .favorites && library.searchText.isEmpty ? "No Favorites Yet" : "No Matching Devices",
        systemImage: library.filter == .favorites && library.searchText.isEmpty ? "star" : "magnifyingglass"
      )
    } description: {
      if library.filter == .favorites && library.searchText.isEmpty {
        Text("Touch and hold a device and choose Add to Favorites.")
      } else {
        Text("Try a different name or address.")
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 12)
  }

  // MARK: Empty

  private var emptyLibrary: some View {
    VStack(spacing: 18) {
      DeviceHeroView(
        theme: theme,
        colorScheme: effectiveScheme,
        maxImageWidth: isRegularWidth ? 420 : 300
      )
      .frame(height: isRegularWidth ? 300 : 220)
      .allowsHitTesting(false)

      VStack(spacing: 6) {
        Text("No Devices Yet")
          .font(.title3.weight(.bold))
        Text("Add a JetKVM by address, sign in to JetKVM Cloud, or connect once with Quick Connect.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .padding(.horizontal, 24)
      }

      VStack(spacing: 10) {
        Button {
          showAddDevice = true
        } label: {
          Label("Add Device", systemImage: "plus")
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(theme.prominentFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)

        Button("Quick Connect", systemImage: "bolt") { beginQuickConnect() }
          .font(.subheadline.weight(.semibold))
          .padding(.vertical, 6)
      }
      .frame(maxWidth: 420)
      .padding(.horizontal, 24)
    }
    .frame(maxWidth: .infinity)
  }

  // MARK: - Actions

  /// A tap on a widget, the Live Activity, or a Siri or Shortcuts action.
  private func open(_ link: AppDeepLink) {
    switch link {
    case .home:
      break
    case .session(let deviceID):
      if let session = activeSession, session.device.id == deviceID, navigateToSession {
        return
      }
      guard let device = store.devices.first(where: { $0.id == deviceID }) else { return }
      startSession(device: device)
    }
  }

  private func startSession(device: KVMDevice, mode: ConnectMode = .saved) {
    if !device.isQuickConnect { library.markUsed(device) }
    activeSession = KVMSession(device: device, mode: mode)
    navigateToSession = true
  }

  private func beginQuickConnect() {
    quickConnectPassword = ""
    showQuickConnect = true
  }

  private func quickConnect() {
    guard let device = KVMDevice.quickConnect(address: quickConnectAddress) else {
      showInvalidAddress = true
      return
    }
    // Kept only until the next Quick Connect replaces it.
    DeviceCredentials.setPassword(quickConnectPassword.isEmpty ? nil : quickConnectPassword, for: device.id)
    quickConnectPassword = ""
    startSession(device: device)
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

/// A device for the connection editor, and whether it's being added or changed.
struct DeviceDraft: Identifiable {
  var device: KVMDevice
  var isNew: Bool
  var id: String { device.id }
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
