import SwiftUI
import UIKit

/// App-wide appearance, streaming performance, VPN, and support settings.
struct AppSettingsView: View {
  @Bindable var themeStore: ThemeStore
  @State private var appPreferences = AppPreferences.shared
  @State private var linkMonitor = NetworkLinkMonitor()
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var systemScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @Namespace private var appearanceNamespace
  @Namespace private var themeRingNamespace

  @State private var didCopySupportInfo = false
  @State private var showClearSnapshots = false
  @State private var copyCount = 0
  @State private var rainbowBurst = 0

  private var effectiveScheme: ColorScheme { themeStore.colorMode.colorScheme ?? systemScheme }
  private var theme: AppTheme { themeStore.current }
  private var tint: Color { theme.controlTint(for: effectiveScheme) }

  private var maxRefreshRate: Int {
    (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.maximumFramesPerSecond ?? 60
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 22) {
          heroCard
          appearanceSection
          themeSection
          AppIconPicker(theme: theme, colorScheme: effectiveScheme, tint: tint)
          librarySection
          performanceSection
          widgetsSection
          networkSection
          aboutSection
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 32)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
      }
      .background {
        ThemeBackdrop(theme: theme, colorScheme: effectiveScheme, intensity: 0.65)
          .ignoresSafeArea()
          .animation(.smooth(duration: 0.45), value: theme)
          .animation(.smooth(duration: 0.35), value: effectiveScheme)
      }
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
      .sensoryFeedback(.selection, trigger: themeStore.colorMode)
      .sensoryFeedback(.selection, trigger: themeStore.current)
      .sensoryFeedback(.impact(weight: .light), trigger: appPreferences.defaultPerformanceMode)
      .sensoryFeedback(.success, trigger: copyCount)
      .sensoryFeedback(.success, trigger: rainbowBurst)
    }
    .preferredColorScheme(themeStore.colorMode.colorScheme)
    .tint(tint)
  }

  // MARK: - Hero Card

  private var heroCard: some View {
    let isUltra = appPreferences.defaultPerformanceMode == .ultra
    return VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 14) {
        ZStack {
          if !reduceMotion {
            SettingsPulseRing(color: theme.secondaryAccent, isHighActivity: isUltra)
          }
          JetKVMLogoMark(size: 58, fill: logoFill, isBroadcasting: isUltra)
            .shadow(
              color: theme.accent.opacity(effectiveScheme == .dark ? 0.55 : 0.3),
              radius: 12,
              y: 4
            )
            .rotationEffect(.degrees(Double(rainbowBurst) * 360))
            .animation(.bouncy(duration: 0.65), value: rainbowBurst)
        }
        .frame(width: 72, height: 72)

        VStack(alignment: .leading, spacing: 3) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(AppInfo.name)
              .font(.title2.weight(.bold))
              .tracking(-0.4)
            Text("v\(AppInfo.version)")
              .font(.caption.weight(.semibold).monospacedDigit())
              .foregroundStyle(tint)
              .padding(.horizontal, 7)
              .padding(.vertical, 2)
              .background(tint.opacity(0.14), in: Capsule())
          }
          Text("Control any computer remotely")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(2)
          Text("Build \(AppInfo.build) · \(AppInfo.operatingSystem)")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.tertiary)
            .lineLimit(1)
        }

        Spacer(minLength: 0)
      }

      HStack(spacing: 6) {
        statusPill(text: theme.displayName, systemImage: "paintpalette.fill", isAccent: false)
        statusPill(
          text: isUltra ? "Ultra · \(linkMonitor.current.shortLabel)" : "Standard",
          systemImage: appPreferences.defaultPerformanceMode.systemImage,
          isAccent: isUltra
        )
        Spacer(minLength: 0)
      }

      JetKVMSignalStrip(
        color: theme.secondaryAccent,
        accent: tint,
        isUltra: isUltra,
        reduceMotion: reduceMotion
      )
    }
    .padding(16)
    .background {
      ThemedCardBackground(theme: theme, colorScheme: effectiveScheme, cornerRadius: 22, isHighlighted: true)
        .overlay(alignment: .topTrailing) {
          DotGridPattern(color: tint)
            .frame(width: 170, height: 120)
            .mask(RadialGradient(colors: [.white, .clear], center: .topTrailing, startRadius: 0, endRadius: 150))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .allowsHitTesting(false)
        }
    }
    .contentShape(Rectangle())
    .onLongPressGesture(minimumDuration: 1, perform: unlockRainbow)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(AppInfo.name), version \(AppInfo.versionAndBuild), theme \(theme.displayName)")
    .accessibilityHint("Touch and hold to reveal a hidden theme")
    .accessibilityAction(named: Text("Unlock Rainbow theme"), unlockRainbow)
  }

  /// JetKVM's own blue for the JetKVM theme; other themes colour the mark their way.
  private var logoFill: AnyShapeStyle {
    theme == .jetkvm ? AnyShapeStyle(Color(hex: "#1D4ED8")) : AnyShapeStyle(theme.prominentGradient)
  }

  private func statusPill(text: String, systemImage: String, isAccent: Bool) -> some View {
    Label(text, systemImage: systemImage)
      .font(.caption2.weight(.semibold))
      .lineLimit(1)
      .foregroundStyle(isAccent ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary))
      .padding(.horizontal, 8)
      .padding(.vertical, 3)
      .background(
        (isAccent ? tint : Color.primary).opacity(isAccent ? 0.14 : 0.07),
        in: Capsule()
      )
  }

  // MARK: - Appearance

  private var appearanceSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SettingsSectionHeader(
        title: "Appearance",
        systemImage: "circle.lefthalf.filled",
        tint: tint
      )

      HStack(spacing: 4) {
        ForEach(AppColorMode.allCases) { mode in
          let isSelected = themeStore.colorMode == mode
          Button {
            withAnimation(.bouncy(duration: 0.38)) {
              themeStore.colorMode = mode
            }
          } label: {
            Label(mode.displayName, systemImage: mode.systemImage)
              .font(.subheadline.weight(.semibold))
              .symbolEffect(.bounce, value: isSelected)
              .lineLimit(1)
              .minimumScaleFactor(0.8)
              .frame(maxWidth: .infinity)
              .padding(.vertical, 10)
              .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(tint))
              .background {
                if isSelected {
                  RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.prominentGradient)
                    .matchedGeometryEffect(id: "appearancePill", in: appearanceNamespace)
                    .shadow(color: theme.accent.opacity(0.28), radius: 6, y: 2)
                }
              }
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
      }
      .padding(5)
      .background {
        ThemedCardBackground(theme: theme, colorScheme: effectiveScheme, cornerRadius: 16)
      }

      Text("Follow your device appearance or keep JetKVM in dark or light mode.")
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }
  }

  // MARK: - Color Theme

  private var themeSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        SettingsSectionHeader(title: "Color Theme", systemImage: "sparkles", tint: tint)
        Spacer()
        if !themeStore.isDefault {
          Button("Reset") {
            withAnimation(.bouncy) { themeStore.resetToDefaults() }
          }
          .font(.caption.weight(.semibold))
          .foregroundStyle(tint)
          .padding(.horizontal, 10)
          .padding(.vertical, 4)
          .background(tint.opacity(0.14), in: Capsule())
          .transition(.scale.combined(with: .opacity))
        }
      }

      LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 10)], spacing: 14) {
        ForEach(themeStore.availableThemes) { candidate in
          ThemeTileView(
            theme: candidate,
            isSelected: theme == candidate,
            colorScheme: effectiveScheme,
            ringNamespace: themeRingNamespace
          ) {
            withAnimation(.bouncy(duration: 0.42)) {
              themeStore.current = candidate
            }
          }
        }
      }
      .padding(14)
      .background {
        ThemedCardBackground(theme: theme, colorScheme: effectiveScheme, cornerRadius: 20)
      }
    }
  }

  // MARK: - Device Library

  private var librarySection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SettingsSectionHeader(title: "Device Library", systemImage: "rectangle.stack", tint: tint)

      HStack(spacing: 10) {
        ForEach(LibraryLayout.allCases) { layout in
          LibraryLayoutOption(
            layout: layout,
            isSelected: appPreferences.libraryLayout == layout,
            theme: theme,
            colorScheme: effectiveScheme,
            tint: tint
          ) {
            withAnimation(.bouncy(duration: 0.38)) {
              appPreferences.libraryLayout = layout
            }
          }
        }
      }
      .sensoryFeedback(.selection, trigger: appPreferences.libraryLayout)

      Text("How your devices appear on the home screen. You can also switch from the \(Image(systemName: "line.3.horizontal.decrease")) menu there.")
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }
  }

  // MARK: - Performance Mode

  private var isUltraDefault: Bool { appPreferences.defaultPerformanceMode == .ultra }

  private var performanceSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        SettingsSectionHeader(title: "Performance Mode", systemImage: "bolt.horizontal.fill", tint: tint)
        Spacer()
        Label(linkMonitor.current.title, systemImage: linkMonitor.current.systemImage)
          .font(.caption2.weight(.semibold))
          .foregroundStyle(linkMonitor.current.isDataConstrained ? .orange : tint)
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(
            (linkMonitor.current.isDataConstrained ? Color.orange : tint).opacity(0.14),
            in: Capsule()
          )
          .accessibilityLabel("Current network: \(linkMonitor.current.title)")
      }

      VStack(alignment: .leading, spacing: 14) {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: 10) {
            ForEach(StreamPerformanceMode.allCases) { mode in
              modeCard(for: mode)
            }
          }
          VStack(spacing: 10) {
            ForEach(StreamPerformanceMode.allCases) { mode in
              modeCard(for: mode)
            }
          }
        }

        if isUltraDefault {
          adaptiveRangePanel
            .transition(.opacity.combined(with: .move(edge: .top)))
        }

        Divider()
          .overlay(Color.primary.opacity(0.08))

        VStack(spacing: 12) {
          Toggle(isOn: $appPreferences.adaptToMobileData) {
            SettingsToggleLabel(
              title: "Smart Mobile Data Tuning",
              subtitle: "Starts lower and caps quality on mobile data and Low Data Mode, so video stays sharp without stalling",
              systemImage: "leaf.fill",
              tint: .green
            )
          }
          .tint(tint)

          Divider()
            .overlay(Color.primary.opacity(0.06))

          Toggle(isOn: $appPreferences.proMotionBoost) {
            SettingsToggleLabel(
              title: maxRefreshRate >= 90 ? "\(maxRefreshRate) Hz ProMotion & Instant Frames" : "Instant Frames",
              subtitle: maxRefreshRate >= 90
                ? "Drives the highest refresh rate and drops stale frames. Pauses when the phone is warm or in Low Power Mode."
                : "Always shows the newest frame instead of queued ones",
              systemImage: "gauge.with.dots.needle.67percent",
              tint: tint
            )
          }
          .tint(tint)
        }
      }
      .padding(14)
      .background {
        ThemedCardBackground(theme: theme, colorScheme: effectiveScheme, cornerRadius: 20)
      }
      .animation(.bouncy(duration: 0.35), value: appPreferences.defaultPerformanceMode)
      .animation(.snappy, value: appPreferences.adaptToMobileData)
      .animation(.snappy, value: linkMonitor.current)

      Text("The default for every device. Change it for one device from its session, or choose Connect with Ultra Performance from a device card.")
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }
  }

  private func modeFeatures(for mode: StreamPerformanceMode) -> [(text: String, systemImage: String)] {
    switch mode {
    case .standard:
      return [
        ("Device's saved quality", "slider.horizontal.3"),
        ("Standard frame pacing", "film"),
        ("Least work for the phone", "battery.75percent")
      ]
    case .ultra:
      return [
        ("Adapts every second", "waveform.path.ecg"),
        ("Newest frame first", "bolt.fill"),
        ("Guards against lag & heat", "shield.lefthalf.filled")
      ]
    }
  }

  private func modeCard(for mode: StreamPerformanceMode) -> some View {
    let isSelected = appPreferences.defaultPerformanceMode == mode
    return Button {
      withAnimation(.bouncy(duration: 0.38)) {
        appPreferences.defaultPerformanceMode = mode
      }
    } label: {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Image(systemName: mode.systemImage)
            .font(.system(size: 16, weight: .semibold))
            .symbolEffect(.bounce, value: isSelected)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(tint))
            .frame(width: 34, height: 34)
            .background {
              RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? AnyShapeStyle(theme.prominentGradient) : AnyShapeStyle(tint.opacity(0.13)))
            }
            .shadow(color: theme.accent.opacity(isSelected ? 0.35 : 0), radius: 6, y: 2)

          Spacer(minLength: 4)

          Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(isSelected ? AnyShapeStyle(tint) : AnyShapeStyle(.tertiary))
            .contentTransition(.symbolEffect(.replace))
        }

        Text(mode.title)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.primary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)

        VStack(alignment: .leading, spacing: 5) {
          ForEach(modeFeatures(for: mode), id: \.text) { feature in
            Label {
              Text(feature.text)
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
              Image(systemName: feature.systemImage)
                .foregroundStyle(isSelected ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary))
                .frame(width: 14)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(12)
      .background {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .fill(tint.opacity(isSelected ? (effectiveScheme == .dark ? 0.16 : 0.09) : 0.03))
          .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
              .strokeBorder(
                isSelected ? tint.opacity(0.65) : Color.primary.opacity(0.08),
                lineWidth: isSelected ? 1.5 : 1
              )
          }
      }
      .scaleEffect(isSelected ? 1.0 : 0.985)
    }
    .buttonStyle(SettingsTilePressStyle())
    .accessibilityElement(children: .combine)
    .accessibilityLabel(mode.title)
    .accessibilityValue(isSelected ? "Selected" : "")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityHint(mode.detail)
  }

  /// Where Ultra starts and how high it may climb on each kind of network,
  /// as bars on a 0–100% scale, with the current network marked.
  private var adaptiveRangePanel: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 6) {
        Image(systemName: "chart.bar.xaxis")
          .font(.caption.weight(.bold))
          .foregroundStyle(tint)
        Text("Adaptive quality")
          .font(.footnote.weight(.semibold))
        Spacer()
        Text("start → best")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }

      ForEach([NetworkLinkCondition.wifi, .cellular, .lowData], id: \.self) { link in
        adaptiveRangeRow(for: link)
      }

      if ProcessInfo.processInfo.isLowPowerModeEnabled {
        Label("Low Power Mode is on: the refresh boost pauses, quality still adapts.", systemImage: "battery.25percent")
          .font(.caption2)
          .foregroundStyle(.orange)
      }
    }
    .padding(12)
    .background {
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(Color.primary.opacity(effectiveScheme == .dark ? 0.05 : 0.03))
    }
  }

  private func adaptiveRangeRow(for link: NetworkLinkCondition) -> some View {
    let adapt = appPreferences.adaptToMobileData
    let start = UltraPerformanceMonitor.initialQuality(for: link, adaptToMobileData: adapt)
    let best = UltraPerformanceMonitor.ceilingQuality(for: link, adaptToMobileData: adapt, isThrottled: false)
    let isCurrent = linkMonitor.current == link || (link == .wifi && linkMonitor.current == .unknown)
    let low = Int((start * 100).rounded())
    let high = Int((best * 100).rounded())

    return HStack(spacing: 10) {
      Label(link.shortLabel, systemImage: link.systemImage)
        .font(.caption.weight(isCurrent ? .semibold : .regular))
        .foregroundStyle(isCurrent ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary))
        .frame(width: 92, alignment: .leading)
        .lineLimit(1)

      GeometryReader { proxy in
        let width = proxy.size.width
        ZStack(alignment: .leading) {
          Capsule()
            .fill(Color.primary.opacity(0.08))
          Capsule()
            .fill(LinearGradient(
              colors: [tint.opacity(isCurrent ? 0.55 : 0.3), isCurrent ? tint : tint.opacity(0.5)],
              startPoint: .leading,
              endPoint: .trailing
            ))
            .frame(width: max(8, width * (best - start) + 8))
            .offset(x: width * start - 4)
          Circle()
            .fill(.white)
            .frame(width: 6, height: 6)
            .shadow(color: .black.opacity(0.25), radius: 1)
            .offset(x: width * start - 3)
        }
        .frame(height: 8)
        .frame(maxHeight: .infinity)
      }
      .frame(height: 14)

      Text(low == high ? "\(low)%" : "\(low)–\(high)%")
        .font(.caption2.weight(.semibold).monospacedDigit())
        .foregroundStyle(isCurrent ? .primary : .secondary)
        .contentTransition(.numericText())
        .frame(width: 60, alignment: .trailing)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(link.title)\(isCurrent ? ", current network" : "")")
    .accessibilityValue("Starts at \(low) percent, up to \(high) percent")
  }

  // MARK: - Snapshots & Widgets

  private var widgetsSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SettingsSectionHeader(title: "Snapshots & Widgets", systemImage: "photo.on.rectangle.angled", tint: tint)

      VStack(spacing: 12) {
        Toggle(isOn: $appPreferences.showsScreenInWidgets) {
          SettingsToggleLabel(
            title: "Screen Snapshots",
            subtitle: "Device cards and widgets show each JetKVM's screen from its last session. Widgets hide it while your phone is locked.",
            systemImage: "photo.on.rectangle.angled",
            tint: tint
          )
        }
        .tint(tint)
        .onChange(of: appPreferences.showsScreenInWidgets) { _, shows in
          if !shows { WidgetSync.removeAllPreviews() }
        }

        Divider()
          .overlay(Color.primary.opacity(0.06))

        Button(role: .destructive) {
          showClearSnapshots = true
        } label: {
          Label("Clear All Snapshots", systemImage: "trash")
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.red)
        .confirmationDialog("Clear all snapshots?", isPresented: $showClearSnapshots, titleVisibility: .visible) {
          Button("Clear", role: .destructive) { WidgetSync.removeAllPreviews() }
        } message: {
          Text("Snapshots are deleted and taken again during your next session.")
        }

        Divider()
          .overlay(Color.primary.opacity(0.06))

        settingsHint(
          systemImage: "plus.square.on.square",
          text: "To add a widget, touch and hold the Home Screen or Lock Screen, tap Edit, then add a widget and search for JetKVM."
        )
        settingsHint(
          systemImage: "waveform",
          text: "Say “Connect to <device name> with JetKVM” to Siri, or use the Connect to Device action in Shortcuts."
        )
      }
      .padding(14)
      .background {
        ThemedCardBackground(theme: theme, colorScheme: effectiveScheme, cornerRadius: 20)
      }
    }
  }

  private func settingsHint(systemImage: String, text: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: systemImage)
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(tint)
        .frame(width: 30, height: 30)
        .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
      Text(text)
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - Network

  private var networkSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SettingsSectionHeader(title: "Network & VPN", systemImage: "network", tint: tint)

      Button {
        if let url = URL(string: "tailscale://") {
          UIApplication.shared.open(url)
        }
      } label: {
        HStack(spacing: 12) {
          Image(systemName: "network.badge.shield.half.filled")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 38, height: 38)
            .background(theme.prominentGradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

          VStack(alignment: .leading, spacing: 2) {
            Text("Open Tailscale")
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(.primary)
            Text("Enable your Tailnet VPN before connecting remotely")
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(2)
          }

          Spacer()

          Image(systemName: "arrow.up.right")
            .font(.caption.weight(.bold))
            .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background {
          ThemedCardBackground(theme: theme, colorScheme: effectiveScheme, cornerRadius: 20)
        }
      }
      .buttonStyle(SettingsTilePressStyle())
      .accessibilityHint("Opens the Tailscale app to manually enable the VPN")
    }
  }

  // MARK: - About & Support

  private var aboutSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      SettingsSectionHeader(title: "About & Support", systemImage: "info.circle", tint: tint)

      VStack(spacing: 0) {
        ForEach(Array(AppLink.allCases.enumerated()), id: \.element.id) { index, link in
          if index > 0 {
            Divider()
              .padding(.leading, 52)
              .overlay(Color.primary.opacity(0.06))
          }
          Link(destination: link.url) {
            HStack(spacing: 12) {
              Image(systemName: link.systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

              Text(link.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)

              Spacer()

              Image(systemName: "arrow.up.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
          }
          .accessibilityHint("Opens in Safari")
        }

        Divider()
          .padding(.leading, 52)
          .overlay(Color.primary.opacity(0.06))

        Button {
          copySupportInfo()
        } label: {
          HStack(spacing: 12) {
            Image(systemName: didCopySupportInfo ? "checkmark" : "doc.on.doc")
              .font(.system(size: 14, weight: .semibold))
              .contentTransition(.symbolEffect(.replace))
              .foregroundStyle(didCopySupportInfo ? .green : tint)
              .frame(width: 30, height: 30)
              .background(
                (didCopySupportInfo ? Color.green : tint).opacity(0.12),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
              )

            Text(didCopySupportInfo ? "Copied Support Info" : "Copy Support Info")
              .font(.subheadline.weight(.medium))
              .foregroundStyle(didCopySupportInfo ? .green : .primary)

            Spacer()

            Text(AppInfo.deviceModel)
              .font(.caption2.monospaced())
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 12)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Copies the app version, system version, and device model")
      }
      .background {
        ThemedCardBackground(theme: theme, colorScheme: effectiveScheme, cornerRadius: 20)
      }
    }
  }

  // MARK: - Actions

  private func unlockRainbow() {
    rainbowBurst += 1
    withAnimation(.bouncy(duration: 0.5)) {
      themeStore.unlockRainbow()
    }
  }

  private func copySupportInfo() {
    UIPasteboard.general.string = AppInfo.supportSummary(appending: [
      "Theme: \(theme.displayName), \(themeStore.colorMode.displayName)",
      "Performance Default: \(appPreferences.defaultPerformanceMode.title)"
    ])
    copyCount += 1
    withAnimation(.bouncy) { didCopySupportInfo = true }
    let copy = copyCount
    Task {
      try? await Task.sleep(for: .seconds(1.8))
      guard copy == copyCount else { return }
      withAnimation(.bouncy) { didCopySupportInfo = false }
    }
  }
}

// MARK: - Supporting Views

/// Subtle signal ring radiating around the JetKVM app mark, echoing the connecting screen.
private struct SettingsPulseRing: View {
  let color: Color
  let isHighActivity: Bool

  private var cycle: TimeInterval { isHighActivity ? 1.8 : 2.8 }

  var body: some View {
    TimelineView(.animation) { context in
      let time = context.date.timeIntervalSinceReferenceDate
      ZStack {
        ForEach(0..<2, id: \.self) { index in
          let offset = Double(index) * 0.5
          let progress = (time / cycle + offset).truncatingRemainder(dividingBy: 1)
          RoundedRectangle(cornerRadius: 16 + progress * 10, style: .continuous)
            .stroke(color.opacity(0.42 * (1 - progress)), lineWidth: 1.5)
            .frame(width: 58, height: 58)
            .scaleEffect(1 + progress * 0.38)
        }
      }
    }
    .accessibilityHidden(true)
  }
}

/// A live JetKVM telemetry signal strip along the hero card that accelerates in Ultra Performance.
private struct JetKVMSignalStrip: View {
  let color: Color
  let accent: Color
  let isUltra: Bool
  let reduceMotion: Bool

  var body: some View {
    TimelineView(.animation(paused: reduceMotion)) { context in
      let time = context.date.timeIntervalSinceReferenceDate
      let speed = isUltra ? 0.55 : 0.25
      let phase = reduceMotion ? 0.5 : (time * speed).truncatingRemainder(dividingBy: 1)

      GeometryReader { proxy in
        let width = proxy.size.width
        let x = width * phase

        ZStack(alignment: .leading) {
          Capsule()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 3)

          Capsule()
            .fill(
              LinearGradient(
                colors: [.clear, accent.opacity(0.75), color, .clear],
                startPoint: .leading,
                endPoint: .trailing
              )
            )
            .frame(width: max(width * (isUltra ? 0.42 : 0.26), 44), height: 3)
            .offset(x: x - width * 0.2)
            .mask(Capsule())
        }
      }
      .frame(height: 3)
    }
    .accessibilityHidden(true)
  }
}

private struct ThemeTileView: View {
  let theme: AppTheme
  let isSelected: Bool
  let colorScheme: ColorScheme
  let ringNamespace: Namespace.ID
  let onSelect: () -> Void

  var body: some View {
    Button(action: onSelect) {
      VStack(spacing: 7) {
        ZStack {
          RoundedRectangle(cornerRadius: 15, style: .continuous)
            .fill(LinearGradient(colors: theme.swatchColors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 46, height: 46)
            .overlay {
              if theme.hasSheen {
                ThemeSheen()
                  .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
              }
            }
            .shadow(
              color: theme.secondaryAccent.opacity(isSelected ? (colorScheme == .dark ? 0.48 : 0.28) : 0),
              radius: 8,
              y: 2
            )
            .overlay {
              if isSelected {
                Image(systemName: "checkmark")
                  .font(.system(size: 16, weight: .bold))
                  .foregroundStyle(theme.swatchForeground)
                  .frame(width: 24, height: 24)
                  .background(.black.opacity(theme == .rainbow ? 0.55 : 0), in: Circle())
                  .transition(.scale.combined(with: .opacity))
              }
            }
            .padding(4)
            .overlay {
              if isSelected {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                  .strokeBorder(
                    LinearGradient(colors: theme.swatchColors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 2
                  )
                  .matchedGeometryEffect(id: "themeSelectionRing", in: ringNamespace)
              }
            }
        }
        .scaleEffect(isSelected ? 1.04 : 1.0)

        Text(theme.displayName)
          .font(.caption.weight(isSelected ? .semibold : .regular))
          .foregroundStyle(isSelected ? .primary : .secondary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(SettingsTilePressStyle())
    .accessibilityLabel(theme.displayName)
    .accessibilityValue(isSelected ? "Selected" : "")
  }
}

/// One choice in Device Library: a small drawing of the layout, its name and
/// what it's good for.
private struct LibraryLayoutOption: View {
  let layout: LibraryLayout
  let isSelected: Bool
  let theme: AppTheme
  let colorScheme: ColorScheme
  let tint: Color
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 10) {
        miniature
          .frame(height: 78)
          .frame(maxWidth: .infinity)
          .padding(10)
          .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Label(layout.title, systemImage: layout.systemImage)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(.primary)
            Spacer(minLength: 4)
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
              .font(.body)
              .foregroundStyle(isSelected ? AnyShapeStyle(tint) : AnyShapeStyle(.tertiary))
              .contentTransition(.symbolEffect(.replace))
          }
          Text(layout.detail)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(10)
      .frame(maxHeight: .infinity, alignment: .top)
      .background {
        ThemedCardBackground(theme: theme, colorScheme: colorScheme, cornerRadius: 18, isHighlighted: isSelected)
      }
      .overlay {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .strokeBorder(tint, lineWidth: isSelected ? 2 : 0)
      }
      .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(layout.title)
    .accessibilityValue(layout.detail)
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
  }

  @ViewBuilder
  private var miniature: some View {
    switch layout {
    case .snapshots:
      Grid(horizontalSpacing: 6, verticalSpacing: 6) {
        GridRow { screenTile(0); screenTile(1) }
        GridRow { screenTile(2); screenTile(3) }
      }
    case .iconList:
      VStack(spacing: 7) {
        ForEach(0..<4, id: \.self) { index in
          HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
              .fill(theme.prominentGradient)
              .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 2) {
              Capsule().fill(Color.primary.opacity(0.28)).frame(width: [46, 36, 52, 40][index], height: 3)
              Capsule().fill(Color.primary.opacity(0.14)).frame(width: [30, 40, 26, 34][index], height: 3)
            }
            Spacer(minLength: 0)
          }
        }
      }
    }
  }

  /// A little "screen" with a status dot.
  private func screenTile(_ index: Int) -> some View {
    RoundedRectangle(cornerRadius: 5, style: .continuous)
      .fill(
        LinearGradient(
          colors: [theme.accent.opacity(0.55 - Double(index) * 0.08), theme.secondaryAccent.opacity(0.3)],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
      )
      .overlay(alignment: .topLeading) {
        Circle()
          .fill(index == 2 ? Color.gray : Color.green)
          .frame(width: 4, height: 4)
          .padding(4)
      }
      .accessibilityHidden(true)
  }
}
