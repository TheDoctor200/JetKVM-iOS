import SwiftUI

struct AppSettingsView: View {
  @Bindable var themeStore: ThemeStore
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var systemScheme
  @State private var didCopySupportInfo = false
  @State private var copyCount = 0

  private var effectiveScheme: ColorScheme { themeStore.colorMode.colorScheme ?? systemScheme }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          if #available(iOS 26.0, *) {
            HStack(spacing: 0) {
              ForEach(AppColorMode.allCases) { mode in
                Button {
                  withAnimation(.bouncy) { themeStore.colorMode = mode }
                } label: {
                  Text(mode.displayName)
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(themeStore.colorMode == mode ? .white : themeStore.current.controlTint(for: effectiveScheme))
                    .background(themeStore.colorMode == mode ? themeStore.current.accent : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
              }
            }
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(themeStore.current.accent.opacity(0.3), lineWidth: 1))
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
          } else {
            HStack(spacing: 0) {
              ForEach(AppColorMode.allCases) { mode in
                Button {
                  withAnimation(.bouncy) { themeStore.colorMode = mode }
                } label: {
                  Text(mode.displayName)
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(themeStore.colorMode == mode ? .white : themeStore.current.controlTint(for: effectiveScheme))
                    .background(themeStore.colorMode == mode ? themeStore.current.accent : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
              }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(themeStore.current.accent.opacity(0.3), lineWidth: 1))
            .listRowBackground(themeStore.current.cardBackground(for: effectiveScheme))
          }
        } header: {
          Text("Appearance")
        } footer: {
          Text("Follow your device setting or choose a fixed appearance.")
        }
        .listRowBackground(themeStore.current.cardBackground(for: effectiveScheme))

        Section {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)], spacing: 16) {
            ForEach(themeStore.availableThemes) { theme in
              ThemeChipView(theme: theme, isSelected: themeStore.current == theme) {
                withAnimation(.bouncy) { themeStore.current = theme }
              }
            }
          }
          .padding(.vertical, 8)
          .listRowBackground(Color.clear)
        } header: {
          HStack {
            Text("Color Theme")
            Spacer()
            if !themeStore.isDefault {
              Button("Reset") {
                withAnimation(.bouncy) { themeStore.resetToDefaults() }
              }
              .textCase(nil)
            }
          }
        }

        
        Section("Network") {
          if #available(iOS 26.0, *) {
            Button(action: {
              if let url = URL(string: "tailscale://") {
                UIApplication.shared.open(url)
              }
            }) {
              Label("Open Tailscale", systemImage: "network")
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.glass)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .accessibilityHint("Opens the Tailscale app to manually enable the VPN")
          } else {
            Button(action: {
              if let url = URL(string: "tailscale://") {
                UIApplication.shared.open(url)
              }
            }) {
              Label("Open Tailscale", systemImage: "network")
                .foregroundStyle(themeStore.current.controlTint(for: effectiveScheme))
            }
            .accessibilityHint("Opens the Tailscale app to manually enable the VPN")
            .listRowBackground(themeStore.current.cardBackground(for: effectiveScheme))
          }
        }

        Section("About") {
          HStack(spacing: 14) {
            ThemedAppIcon(theme: themeStore.current, size: 52)
            VStack(alignment: .leading, spacing: 2) {
              Text(AppInfo.name).font(.headline)
              Text("Version \(AppInfo.versionAndBuild)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
          }
          .padding(.vertical, 4)
          .accessibilityElement(children: .combine)
          .contentShape(Rectangle())
          .onLongPressGesture(minimumDuration: 1, perform: unlockRainbow)
          .accessibilityHint("Touch and hold to reveal a hidden theme")
          .accessibilityAction(named: Text("Unlock Rainbow theme"), unlockRainbow)

          ForEach(AppLink.allCases) { link in
            Link(destination: link.url) {
              Label(link.title, systemImage: link.systemImage)
            }
            .accessibilityHint("Opens in Safari")
          }

          Button {
            copySupportInfo()
          } label: {
            Label(didCopySupportInfo ? "Copied" : "Copy Support Info",
                  systemImage: didCopySupportInfo ? "checkmark" : "doc.on.doc")
          }
          .accessibilityHint("Copies the app version, system version, and device model")
        }
        .listRowBackground(themeStore.current.cardBackground(for: effectiveScheme))
      }
      .scrollContentBackground(.hidden)
      .background {
        ThemeBackdrop(theme: themeStore.current, colorScheme: effectiveScheme, intensity: 0.3)
          .ignoresSafeArea()
      }
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
      .sensoryFeedback(.success, trigger: copyCount)
      .sensoryFeedback(.success, trigger: themeStore.rainbowUnlocked)
    }
    .preferredColorScheme(themeStore.colorMode.colorScheme)
    .tint(themeStore.current.controlTint(for: effectiveScheme))
  }

  private func unlockRainbow() {
    withAnimation(.bouncy) { themeStore.unlockRainbow() }
  }

  private func copySupportInfo() {
    UIPasteboard.general.string = AppInfo.supportSummary(appending: [
      "Theme: \(themeStore.current.displayName), \(themeStore.colorMode.displayName)"
    ])
    copyCount += 1
    withAnimation(.bouncy) { didCopySupportInfo = true }
    let copy = copyCount
    Task {
      try? await Task.sleep(for: .seconds(1.6))
      guard copy == copyCount else { return }
      withAnimation(.bouncy) { didCopySupportInfo = false }
    }
  }
}

private struct ThemeChipView: View {
  let theme: AppTheme
  let isSelected: Bool
  let onSelect: () -> Void

  var body: some View {
    Button(action: onSelect) {
      VStack(spacing: 7) {
        Circle()
          .fill(LinearGradient(colors: theme.swatchColors, startPoint: .topLeading, endPoint: .bottomTrailing))
          .frame(width: 42, height: 42)
          .overlay {
            if theme.hasSheen { ThemeSheen().clipShape(Circle()) }
          }
          .shadow(color: theme.secondaryAccent.opacity(theme.hasSheen && isSelected ? (theme == .dune ? 0.25 : 0.45) : 0), radius: 8)
          .overlay {
            if isSelected {
              Image(systemName: "checkmark")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(theme.swatchForeground)
                .frame(width: 24, height: 24)
                .background(.black.opacity(theme == .rainbow ? 0.6 : 0), in: Circle())
            }
          }
          .padding(4)
          .overlay {
            Circle()
              .strokeBorder(
                LinearGradient(colors: isSelected ? theme.swatchColors : [.clear], startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 2
              )
          }
        Text(theme.displayName)
          .font(.caption)
          .foregroundStyle(.primary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(theme.displayName)
    .accessibilityValue(isSelected ? "Selected" : "")
  }
}
