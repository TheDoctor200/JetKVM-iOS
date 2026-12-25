import SwiftUI

/// Settings that live on the JetKVM itself: streaming performance, USB, its own
/// little screen, updates, and developer options. Laid out as cards in the same
/// style as the app's own settings, with the device front and centre.
struct DeviceSettingsView: View {
  let session: KVMSession
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var qualityFactor: Double = 1
  @State private var videoInput = VideoInputState()
  @State private var displayRotation = "270"
  @State private var backlight = BacklightSettings(maxBrightness: 64, dimAfter: 120, offAfter: 1800)
  @State private var usbEmulationEnabled = true
  @State private var jigglerEnabled = false
  @State private var massStorageMode = "cdrom"
  @State private var devModeEnabled = false
  @State private var autoUpdateEnabled = true
  @State private var updatePending = false
  @State private var version: DeviceVersion?
  @State private var edid = ""
  @State private var sshKey = ""
  @State private var editingSSHKey = false
  @State private var editingEDID = false
  @State private var isLoading = true
  @State private var hasLoaded = false
  @State private var status: StatusMessage?
  @State private var appliedDisplayCount = 0
  @Namespace private var modeNamespace

  private let rotations = ["0", "90", "180", "270"]

  private var tint: Color { theme.controlTint(for: colorScheme) }

  var body: some View {
    ScrollView {
      VStack(spacing: 22) {
        deviceHero
          .settingsCardEntrance(index: 0)
        performanceSection
          .settingsCardEntrance(index: 1)
        usbSection
          .settingsCardEntrance(index: 2)
        screenSection
          .settingsCardEntrance(index: 3)
        maintenanceSection
          .settingsCardEntrance(index: 4)
        developerSection
          .settingsCardEntrance(index: 5)
      }
      .padding(.horizontal, 16)
      .padding(.top, 8)
      .padding(.bottom, 32)
      .frame(maxWidth: 680)
      .frame(maxWidth: .infinity)
    }
    .statusMessage($status)
    .task { await load() }
    .refreshable { await load() }
    .sensoryFeedback(.selection, trigger: session.performance.mode)
    .sensoryFeedback(.selection, trigger: displayRotation)
    .sensoryFeedback(.success, trigger: appliedDisplayCount)
    .sheet(isPresented: $editingSSHKey) {
      SSHKeyEditorView(key: $sshKey) {
        perform("SSH key saved") { try await session.manager.rpc.setSSHKeyState(sshKey) }
        editingSSHKey = false
      }
    }
    .sheet(isPresented: $editingEDID) {
      EDIDEditorView(edid: $edid) {
        perform("EDID saved") { try await session.manager.rpc.setEDID(edid) }
        editingEDID = false
      }
    }
  }

  // MARK: - Device hero

  private var deviceHero: some View {
    VStack(spacing: 14) {
      HStack(spacing: 14) {
        JetKVMDeviceBadge(
          statusColor: connectionColor,
          glow: theme.secondaryAccent,
          isLive: session.isConnected,
          reduceMotion: reduceMotion
        )

        VStack(alignment: .leading, spacing: 5) {
          Text(session.device.name)
            .font(.title3.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)

          Text(version.map { "JetKVM \($0.appVersion) · System \($0.systemVersion)" } ?? "Reading device…")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .contentTransition(.opacity)

          HStack(spacing: 6) {
            heroPill(
              session.device.connectionType.displayName,
              systemImage: session.device.connectionType.systemImage,
              color: tint
            )
            if session.performance.status.isActive {
              heroPill("Ultra", systemImage: "bolt.horizontal.fill", color: tint)
                .transition(.scale.combined(with: .opacity))
            }
          }
        }

        Spacer(minLength: 0)
      }

      HStack(spacing: 8) {
        statTile(
          title: "Latency",
          value: session.manager.latencyMs > 0 ? "\(session.manager.latencyMs)" : "—",
          unit: session.manager.latencyMs > 0 ? "ms" : nil,
          systemImage: "timer",
          color: latencyColor
        )
        statTile(
          title: "HDMI",
          value: videoInput.hasSignal ? "\(videoInput.width)×\(videoInput.height)" : "No signal",
          unit: nil,
          systemImage: videoInput.hasSignal ? "display" : "display.trianglebadge.exclamationmark",
          color: videoInput.hasSignal ? tint : .orange
        )
        statTile(
          title: "Route",
          value: session.manager.diagnostics.shortRouteLabel ?? "—",
          unit: nil,
          systemImage: "point.3.connected.trianglepath.dotted",
          color: tint
        )
      }
    }
    .padding(16)
    .background {
      ThemedCardBackground(theme: theme, colorScheme: colorScheme, cornerRadius: 22, isHighlighted: true)
    }
    .animation(.bouncy, value: session.performance.status.isActive)
    .accessibilityElement(children: .contain)
  }

  private func heroPill(_ text: String, systemImage: String, color: Color) -> some View {
    Label(text, systemImage: systemImage)
      .font(.caption2.weight(.semibold))
      .lineLimit(1)
      .foregroundStyle(color)
      .padding(.horizontal, 8)
      .padding(.vertical, 3)
      .background(color.opacity(0.14), in: Capsule())
  }

  private func statTile(title: String, value: String, unit: String?, systemImage: String, color: Color) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Label(title, systemImage: systemImage)
        .font(.caption2.weight(.semibold))
        .foregroundStyle(color)
        .lineLimit(1)
      HStack(alignment: .firstTextBaseline, spacing: 2) {
        Text(value)
          .font(.subheadline.weight(.bold).monospacedDigit())
          .contentTransition(.numericText())
          .lineLimit(1)
          .minimumScaleFactor(0.7)
        if let unit {
          Text(unit)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(10)
    .background(color.opacity(colorScheme == .dark ? 0.1 : 0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    .animation(.snappy, value: value)
    .accessibilityElement(children: .combine)
  }

  private var connectionColor: Color {
    switch session.manager.connectionState {
    case .connected: return .green
    case .authenticating, .connecting: return .yellow
    case .disconnected, .failed: return .red
    case .idle: return .gray
    }
  }

  private var latencyColor: Color {
    switch session.manager.latencyMs {
    case 1..<60: return .green
    case 60..<150: return .yellow
    case 150...: return .red
    default: return tint
    }
  }

  // MARK: - Performance

  private var performanceSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        SettingsSectionHeader(title: "Streaming", systemImage: "bolt.horizontal.fill", tint: tint)
        Spacer()
        let link = session.performance.linkCondition
        Label(link.title, systemImage: link.systemImage)
          .font(.caption2.weight(.semibold))
          .foregroundStyle(link.accentColor(default: tint))
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(link.accentColor(default: tint).opacity(0.14), in: Capsule())
          .contentTransition(.opacity)
      }

      VStack(spacing: 14) {
        modePicker

        Group {
          switch session.performance.status {
          case .active(let quality, let link):
            ultraLiveView(quality: quality, link: link)
          case .starting:
            HStack(spacing: 10) {
              LoaderCircleIcon()
                .frame(width: 18, height: 18)
                .foregroundStyle(tint)
              Text("Tuning the stream for \(session.performance.linkCondition.title)…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
              Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
          case .unavailable(let message):
            VStack(alignment: .leading, spacing: 10) {
              Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(.orange)
              Button("Try Ultra Performance Again", systemImage: "arrow.clockwise") {
                session.performance.retry()
              }
              .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          case .standard:
            manualQuality
          }
        }
        .transition(.asymmetric(
          insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)),
          removal: .opacity
        ))
      }
      .padding(14)
      .background {
        ThemedCardBackground(theme: theme, colorScheme: colorScheme, cornerRadius: 20)
      }
      .animation(.bouncy(duration: 0.4), value: session.performance.status)

      Text("Ultra Performance keeps the picture crisp on low mobile data and Wi-Fi: it picks a quality for your connection and adapts every second if the link gets congested.")
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }
  }

  private var modePicker: some View {
    HStack(spacing: 4) {
      ForEach(StreamPerformanceMode.allCases) { mode in
        let isSelected = session.performance.mode == mode
        Button {
          withAnimation(.bouncy(duration: 0.38)) {
            session.performance.setMode(mode)
          }
        } label: {
          Label(mode.shortTitle, systemImage: mode.systemImage)
            .font(.subheadline.weight(.semibold))
            .symbolEffect(.bounce, value: isSelected)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(tint))
            .background {
              if isSelected {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                  .fill(theme.prominentGradient)
                  .matchedGeometryEffect(id: "modePill", in: modeNamespace)
                  .shadow(color: theme.accent.opacity(0.3), radius: 6, y: 2)
              }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode.title)
        .accessibilityHint(mode.detail)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .padding(4)
    .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
  }

  private func ultraLiveView(quality: Double, link: NetworkLinkCondition) -> some View {
    let color = link.accentColor(default: tint)
    return HStack(spacing: 16) {
      QualityGaugeView(quality: quality, color: color, caption: link.shortLabel)

      VStack(alignment: .leading, spacing: 8) {
        Text("Adapting live")
          .font(.subheadline.weight(.semibold))
        liveFact("Quality follows your link second by second", systemImage: "waveform.path.ecg", color: color)
        if session.performance.isThermallyThrottled {
          let isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
          liveFact(
            isLowPower ? "Low Power Mode: refresh boost paused" : "Cooling down: refresh boost paused",
            systemImage: isLowPower ? "battery.25percent" : "thermometer.medium",
            color: .orange
          )
        } else {
          liveFact("Newest frame first, no queued lag", systemImage: "bolt.fill", color: color)
        }
        if link.isDataConstrained {
          liveFact("Saving data on \(link.title)", systemImage: "leaf.fill", color: .green)
        }
      }
      Spacer(minLength: 0)
    }
  }

  private func liveFact(_ text: String, systemImage: String, color: Color) -> some View {
    Label {
      Text(text)
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: systemImage)
        .font(.caption.weight(.semibold))
        .foregroundStyle(color)
    }
  }

  private var manualQuality: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text("Stream quality")
          .font(.subheadline.weight(.medium))
        Spacer()
        Text("\(Int((qualityFactor * 100).rounded()))%")
          .font(.subheadline.weight(.bold).monospacedDigit())
          .foregroundStyle(tint)
          .contentTransition(.numericText(value: qualityFactor))
          .animation(.snappy, value: qualityFactor)
      }
      Slider(value: $qualityFactor, in: 0.1...1) {
        Text("Stream quality")
      } minimumValueLabel: {
        Image(systemName: "dial.low")
          .accessibilityLabel("Lower quality")
      } maximumValueLabel: {
        Image(systemName: "dial.high")
          .accessibilityLabel("Higher quality")
      } onEditingChanged: { editing in
        guard !editing else { return }
        let value = qualityFactor
        Task { try? await session.manager.rpc.setStreamQualityFactor(value) }
      }
      Text("Lower this if the picture stutters over a slow link, or switch to Ultra to have it adjust itself.")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }

  // MARK: - USB

  private var usbSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SettingsSectionHeader(title: "USB", systemImage: "cable.connector", tint: tint)

      VStack(spacing: 12) {
        Toggle(isOn: $usbEmulationEnabled) {
          SettingsToggleLabel(
            title: "USB Emulation",
            subtitle: "The emulated keyboard, mouse, and drive the computer sees",
            systemImage: "cable.connector",
            tint: usbEmulationEnabled ? tint : .secondary
          )
          .symbolEffect(.bounce, value: usbEmulationEnabled)
        }
        .onChange(of: usbEmulationEnabled) { _, value in
          guard hasLoaded else { return }
          perform("USB emulation updated") {
            try await session.manager.rpc.setUSBEmulationState(value)
          }
        }

        cardDivider

        Toggle(isOn: $jigglerEnabled) {
          SettingsToggleLabel(
            title: "Mouse Jiggler",
            subtitle: "Nudges the pointer now and then so the computer stays awake",
            systemImage: "cursorarrow.motionlines",
            tint: jigglerEnabled ? tint : .secondary
          )
          .symbolEffect(.pulse, isActive: jigglerEnabled && !reduceMotion)
        }
        .onChange(of: jigglerEnabled) { _, value in
          guard hasLoaded else { return }
          perform("Jiggler updated") {
            try await session.manager.rpc.setJigglerState(value)
          }
        }

        cardDivider

        HStack {
          SettingsToggleLabel(
            title: "Mass Storage",
            subtitle: "How mounted images appear",
            systemImage: massStorageMode == "cdrom" ? "opticaldisc" : "externaldrive",
            tint: tint
          )
          .contentTransition(.symbolEffect(.replace))
          Spacer(minLength: 8)
          Picker("Mass Storage", selection: $massStorageMode) {
            Text("CD-ROM").tag("cdrom")
            Text("Disk").tag("file")
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .fixedSize()
        }
        .onChange(of: massStorageMode) { _, value in
          guard hasLoaded else { return }
          perform("Mass storage mode updated") {
            try await session.manager.rpc.setMassStorageMode(value)
          }
        }
      }
      .tint(tint)
      .padding(14)
      .background {
        ThemedCardBackground(theme: theme, colorScheme: colorScheme, cornerRadius: 20)
      }

      Text("Turning off USB emulation disconnects the emulated keyboard, mouse, and drive from the computer.")
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }
  }

  // MARK: - JetKVM screen

  private var screenSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SettingsSectionHeader(title: "JetKVM's Own Screen", systemImage: "rectangle.on.rectangle", tint: tint)

      VStack(spacing: 14) {
        HStack(spacing: 16) {
          JetKVMScreenPreview(
            rotationDegrees: Double(displayRotation) ?? 0,
            brightness: Double(backlight.maxBrightness) / 255,
            tint: tint
          )

          VStack(alignment: .leading, spacing: 8) {
            Text("Rotation")
              .font(.subheadline.weight(.medium))
            Picker("Rotation", selection: $displayRotation) {
              ForEach(rotations, id: \.self) { Text("\($0)°").tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
          }
        }
        .onChange(of: displayRotation) { _, value in
          guard hasLoaded else { return }
          perform("Display rotation updated") {
            try await session.manager.rpc.setDisplayRotation(value)
          }
        }

        cardDivider

        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text("Brightness")
              .font(.subheadline.weight(.medium))
            Spacer()
            Text("\(Int((Double(backlight.maxBrightness) / 255 * 100).rounded()))%")
              .font(.subheadline.weight(.bold).monospacedDigit())
              .foregroundStyle(tint)
              .contentTransition(.numericText())
              .animation(.snappy, value: backlight.maxBrightness)
          }
          Slider(value: brightnessBinding, in: 0...255) {
            Text("Brightness")
          } minimumValueLabel: {
            Image(systemName: "sun.min")
              .accessibilityLabel("Dimmer")
          } maximumValueLabel: {
            Image(systemName: "sun.max.fill")
              .accessibilityLabel("Brighter")
          }
        }

        cardDivider

        Stepper(value: $backlight.dimAfter, in: 0...3600, step: 30) {
          LabeledContent {
            Text(duration(backlight.dimAfter))
              .monospacedDigit()
              .contentTransition(.numericText())
          } label: {
            Label("Dim After", systemImage: "moon")
          }
        }
        .animation(.snappy, value: backlight.dimAfter)

        Stepper(value: $backlight.offAfter, in: 0...3600, step: 60) {
          LabeledContent {
            Text(duration(backlight.offAfter))
              .monospacedDigit()
              .contentTransition(.numericText())
          } label: {
            Label("Turn Off After", systemImage: "moon.zzz")
          }
        }
        .animation(.snappy, value: backlight.offAfter)

        Button {
          perform("Display settings applied") {
            try await session.manager.rpc.setBacklightSettings(backlight)
            await MainActor.run { appliedDisplayCount += 1 }
          }
        } label: {
          Label("Apply to JetKVM", systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .symbolEffect(.bounce, value: appliedDisplayCount)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .foregroundStyle(.white)
            .background(theme.prominentGradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .shadow(color: theme.accent.opacity(0.3), radius: 8, y: 3)
        }
        .buttonStyle(SettingsTilePressStyle())
      }
      .padding(14)
      .background {
        ThemedCardBackground(theme: theme, colorScheme: colorScheme, cornerRadius: 20)
      }

      Text("These settings control the small display on the JetKVM itself. To rotate what you see in this app, use Display in the session's control bar.")
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }
  }

  private var brightnessBinding: Binding<Double> {
    Binding(
      get: { Double(backlight.maxBrightness) },
      set: { backlight.maxBrightness = Int($0.rounded()) }
    )
  }

  // MARK: - Maintenance

  private var maintenanceSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SettingsSectionHeader(title: "Maintenance", systemImage: "wrench.and.screwdriver", tint: tint)

      VStack(spacing: 12) {
        if let version {
          infoRow("App Version", value: version.appVersion, systemImage: "app.badge")
          cardDivider
          infoRow("System Version", value: version.systemVersion, systemImage: "cpu")
          cardDivider
        }

        Toggle(isOn: $autoUpdateEnabled) {
          SettingsToggleLabel(
            title: "Automatic Updates",
            subtitle: "Install new JetKVM firmware on its own",
            systemImage: "arrow.down.circle",
            tint: autoUpdateEnabled ? tint : .secondary
          )
          .symbolEffect(.bounce, value: autoUpdateEnabled)
        }
        .tint(tint)
        .onChange(of: autoUpdateEnabled) { _, value in
          guard hasLoaded else { return }
          perform("Auto update updated") {
            try await session.manager.rpc.setAutoUpdateState(value)
          }
        }

        if updatePending {
          Button {
            perform("Update started") { try await session.manager.rpc.tryUpdate() }
          } label: {
            HStack(spacing: 12) {
              Image(systemName: "arrow.down.app.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .symbolEffect(.pulse, isActive: !reduceMotion)
                .frame(width: 34, height: 34)
                .background(.orange.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
              VStack(alignment: .leading, spacing: 2) {
                Text("Install Pending Update")
                  .font(.subheadline.weight(.semibold))
                  .foregroundStyle(.primary)
                Text("The JetKVM restarts to finish")
                  .font(.caption)
                  .foregroundStyle(.secondary)
              }
              Spacer()
              Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
            }
            .padding(10)
            .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
          }
          .buttonStyle(SettingsTilePressStyle())
          .transition(.scale(scale: 0.95).combined(with: .opacity))
        }
      }
      .padding(14)
      .background {
        ThemedCardBackground(theme: theme, colorScheme: colorScheme, cornerRadius: 20)
      }
      .animation(.bouncy, value: updatePending)
    }
  }

  private func infoRow(_ title: String, value: String, systemImage: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: systemImage)
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(tint)
        .frame(width: 30, height: 30)
        .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      Text(title)
        .font(.subheadline.weight(.medium))
      Spacer()
      Text(value)
        .font(.subheadline.monospacedDigit())
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
    }
    .accessibilityElement(children: .combine)
  }

  // MARK: - Developer

  private var developerSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SettingsSectionHeader(title: "Developer", systemImage: "hammer", tint: tint)

      VStack(spacing: 12) {
        Toggle(isOn: $devModeEnabled) {
          SettingsToggleLabel(
            title: "Developer Mode",
            subtitle: "Enables SSH access to the JetKVM",
            systemImage: "hammer",
            tint: devModeEnabled ? tint : .secondary
          )
          .symbolEffect(.bounce, value: devModeEnabled)
        }
        .tint(tint)
        .onChange(of: devModeEnabled) { _, value in
          guard hasLoaded else { return }
          perform("Developer mode updated") {
            try await session.manager.rpc.setDevModeState(value)
          }
        }

        cardDivider

        navigationRow(
          "SSH Public Key",
          detail: sshKey.isEmpty ? "Not set" : "Set",
          systemImage: "key"
        ) { editingSSHKey = true }

        cardDivider

        navigationRow(
          "EDID",
          detail: edid.isEmpty ? "Default" : String(edid.prefix(12)) + "…",
          systemImage: "display.and.arrow.down"
        ) { editingEDID = true }
      }
      .padding(14)
      .background {
        ThemedCardBackground(theme: theme, colorScheme: colorScheme, cornerRadius: 20)
      }
    }
  }

  private func navigationRow(
    _ title: String,
    detail: String,
    systemImage: String,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: systemImage)
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(tint)
          .frame(width: 30, height: 30)
          .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        Text(title)
          .font(.subheadline.weight(.medium))
          .foregroundStyle(.primary)
        Spacer()
        Text(detail)
          .font(.caption.monospaced())
          .foregroundStyle(.secondary)
          .lineLimit(1)
        Image(systemName: "chevron.right")
          .font(.caption.weight(.bold))
          .foregroundStyle(.tertiary)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(SettingsTilePressStyle())
  }

  private var cardDivider: some View {
    Divider().overlay(Color.primary.opacity(0.06))
  }

  // MARK: - Loading and saving

  private func duration(_ seconds: Int) -> String {
    if seconds == 0 { return "Never" }
    if seconds < 60 { return "\(seconds)s" }
    return "\(seconds / 60) min"
  }

  private func load() async {
    isLoading = true
    defer {
      isLoading = false
      // Changes made while values arrive are the device's own, not the person's,
      // so they're not sent back until loading has finished once.
      Task { @MainActor in hasLoaded = true }
    }

    // Requests go out together; each falls back to its current value on failure so
    // one unsupported call cannot blank the whole screen.
    async let quality = session.manager.rpc.getStreamQualityFactor()
    async let video = session.manager.rpc.getVideoState()
    async let rotation = session.manager.rpc.getDisplayRotation()
    async let backlightSettings = session.manager.rpc.getBacklightSettings()
    async let usb = session.manager.rpc.getUSBEmulationState()
    async let jiggler = session.manager.rpc.getJigglerState()
    async let storage = session.manager.rpc.getMassStorageMode()
    async let dev = session.manager.rpc.getDevModeState()
    async let autoUpdate = session.manager.rpc.getAutoUpdateState()
    async let pending = session.manager.rpc.isUpdatePending()
    async let localVersion = session.manager.rpc.getLocalVersion()
    async let edidValue = session.manager.rpc.getEDID()
    async let ssh = session.manager.rpc.getSSHKeyState()

    qualityFactor = (try? await quality) ?? qualityFactor
    videoInput = (try? await video) ?? session.manager.videoState
    displayRotation = (try? await rotation) ?? displayRotation
    backlight = (try? await backlightSettings) ?? backlight
    usbEmulationEnabled = (try? await usb) ?? usbEmulationEnabled
    jigglerEnabled = (try? await jiggler) ?? jigglerEnabled
    massStorageMode = (try? await storage) ?? massStorageMode
    devModeEnabled = (try? await dev) ?? devModeEnabled
    autoUpdateEnabled = (try? await autoUpdate) ?? autoUpdateEnabled
    updatePending = (try? await pending) ?? false
    version = try? await localVersion
    edid = (try? await edidValue) ?? ""
    sshKey = (try? await ssh) ?? ""
  }

  private func perform(_ successMessage: String, _ operation: @escaping () async throws -> Void) {
    Task {
      do {
        try await operation()
        status = .success(successMessage)
      } catch {
        status = .failure(error.localizedDescription)
      }
    }
  }
}

/// The JetKVM's photo with its status light, a soft breathing glow while live,
/// and a light sweep across it like its little screen waking up.
private struct JetKVMDeviceBadge: View {
  let statusColor: Color
  let glow: Color
  let isLive: Bool
  let reduceMotion: Bool

  var body: some View {
    TimelineView(.animation(paused: reduceMotion || !isLive)) { context in
      let time = context.date.timeIntervalSinceReferenceDate
      let breath = reduceMotion || !isLive ? 0.5 : (sin(time * 2 * .pi / 2.6) + 1) / 2
      let sweep = reduceMotion || !isLive ? -1 : (time / 3.2).truncatingRemainder(dividingBy: 1) * 2.2 - 0.6

      ZStack(alignment: .bottomTrailing) {
        Image("JetKVMDevice")
          .resizable()
          .scaledToFill()
          .frame(width: 64, height: 64)
          .overlay {
            LinearGradient(
              colors: [.clear, .white.opacity(0.35), .clear],
              startPoint: UnitPoint(x: sweep - 0.25, y: 0),
              endPoint: UnitPoint(x: sweep + 0.25, y: 1)
            )
            .blendMode(.plusLighter)
          }
          .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
              .strokeBorder(glow.opacity(0.3 + 0.3 * breath), lineWidth: 1.5)
          }
          .shadow(color: glow.opacity(isLive ? 0.25 + 0.25 * breath : 0.1), radius: 10 + 6 * breath, y: 2)

        Circle()
          .fill(statusColor)
          .frame(width: 12, height: 12)
          .overlay { Circle().strokeBorder(.background, lineWidth: 2) }
          .shadow(color: statusColor.opacity(0.6 * breath), radius: 4)
          .offset(x: 3, y: 3)
      }
    }
    .frame(width: 70, height: 70)
    .accessibilityHidden(true)
  }
}

/// A miniature of the JetKVM's front screen that turns to the chosen rotation
/// and glows with the chosen brightness.
private struct JetKVMScreenPreview: View {
  let rotationDegrees: Double
  let brightness: Double
  let tint: Color

  var body: some View {
    RoundedRectangle(cornerRadius: 6, style: .continuous)
      .fill(Color.black)
      .frame(width: 58, height: 36)
      .overlay {
        VStack(spacing: 2) {
          Text("JetKVM")
            .font(.system(size: 8, weight: .bold, design: .rounded))
          Capsule()
            .fill(tint)
            .frame(width: 22, height: 3)
        }
        .foregroundStyle(.white)
        .opacity(0.25 + 0.75 * brightness)
      }
      .overlay {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .strokeBorder(Color.primary.opacity(0.2), lineWidth: 1)
      }
      .shadow(color: tint.opacity(0.5 * brightness), radius: 4 + 8 * brightness)
      .rotationEffect(.degrees(rotationDegrees))
      .animation(.bouncy(duration: 0.5), value: rotationDegrees)
      .animation(.smooth, value: brightness)
      .frame(width: 64, height: 64)
      .accessibilityHidden(true)
  }
}

private extension View {
  /// Cards rise into place one after another the first time the screen loads.
  func settingsCardEntrance(index: Int) -> some View {
    modifier(SettingsCardEntrance(index: index))
  }
}

private struct SettingsCardEntrance: ViewModifier {
  let index: Int
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var hasAppeared = false

  func body(content: Content) -> some View {
    content
      .opacity(hasAppeared ? 1 : 0)
      .offset(y: hasAppeared || reduceMotion ? 0 : 18)
      .scaleEffect(hasAppeared || reduceMotion ? 1 : 0.98)
      .onAppear {
        withAnimation(.bouncy(duration: 0.55).delay(Double(index) * 0.06)) {
          hasAppeared = true
        }
      }
  }
}

struct SSHKeyEditorView: View {
  @Binding var key: String
  let onSave: () -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      TextEditor(text: $key)
        .font(.system(.footnote, design: .monospaced))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .padding()
        .navigationTitle("SSH Public Key")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") { dismiss() }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") { onSave() }
          }
        }
    }
  }
}


struct EDIDEditorView: View {
  @Binding var edid: String
  let onSave: () -> Void
  @Environment(\.dismiss) private var dismiss

  private let presets: [(String, String)] = [
    ("Default (Empty)", ""),
    ("1080p 60Hz", "00FFFFFFFFFFFF002CB0000000000000001A010380301B78EAE435A3544AA9260F5054A54B00714F8180A9C0A940D1C0010101010101023A801871382D40582C4500DD0C1100001E000000FD00324B1E5311000A202020202020000000FC004A65744B564D2031303830700A000000FF0030303030303030310A202020200049"),
    ("720p 60Hz", "00FFFFFFFFFFFF002CB0000000000000001A010380301B78EAE435A3544AA9260F5054A54B00714F8180A9C0A940D1C0010101010101011D007251D01E206E285500DD0C1100001E000000FD00324B1E5311000A202020202020000000FC004A65744B564D20373230700A000000FF0030303030303030310A202020200078")
  ]

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        ScrollView(.horizontal) {
          HStack {
            ForEach(presets, id: \.0) { preset in
              Button(preset.0) {
                edid = preset.1
              }
              .buttonStyle(.bordered)
            }
          }
          .padding()
        }
        .scrollIndicators(.hidden)
        
        TextEditor(text: $edid)
          .font(.system(.footnote, design: .monospaced))
          .autocorrectionDisabled()
          .textInputAutocapitalization(.never)
          .padding()
      }
      .navigationTitle("EDID")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { onSave() }
        }
      }
    }
  }
}
