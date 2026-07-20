import SwiftUI

struct AppSettingsView: View {
  @Bindable var themeStore: ThemeStore
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var systemScheme

  var effectiveScheme: ColorScheme {
    themeStore.colorMode.colorScheme ?? systemScheme
  }

  var body: some View {
    NavigationStack {
      ZStack {
        LinearGradient(
          colors: themeStore.current.gradientColors(for: effectiveScheme),
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
        .ignoresSafeArea()

        ScrollView {
          VStack(spacing: 28) {
            // Live preview card
            livePreviewCard
              .padding(.horizontal, 20)
              .padding(.top, 12)

            // Appearance mode
            appearanceModeSection
              .padding(.horizontal, 20)

            // Color themes
            colorThemeSection
              .padding(.horizontal, 20)

            Spacer(minLength: 20)
          }
          .padding(.bottom, 40)
        }
      }
      .toolbarBackground(.clear, for: .navigationBar)
      .toolbarColorScheme(effectiveScheme == .dark ? .dark : .light, for: .navigationBar)
      .navigationTitle("Appearance")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
            .fontWeight(.semibold)
            .tint(themeStore.current.accent)
        }
      }
    }
    .preferredColorScheme(themeStore.colorMode.colorScheme)
    .tint(themeStore.current.accent)
  }

  // MARK: - Live Preview

  private var livePreviewCard: some View {
    VStack(spacing: 0) {
      // Preview header
      HStack {
        Image("JetKVMLogo")
          .resizable()
          .scaledToFit()
          .frame(height: 18)
          .colorMultiply(effectiveScheme == .dark ? .white : .black)
        Spacer()
        Circle()
          .fill(themeStore.current.accent)
          .frame(width: 8, height: 8)
        Text("Live Preview")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 10)

      Divider().opacity(0.3)

      // Mini device preview
      HStack(spacing: 14) {
        ZStack {
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(themeStore.current.accent.opacity(0.2))
            .frame(width: 44, height: 44)
          Image("JetKVMDevice")
            .resizable()
            .scaledToFill()
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .saturation(0.6)
            .overlay(
              RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(themeStore.current.accent.opacity(0.2))
            )
        }

        VStack(alignment: .leading, spacing: 3) {
          Text("Home Server")
            .font(.subheadline.weight(.semibold))
          Text("192.168.1.100:80")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .monospaced()
          Label("Local", systemImage: "wifi")
            .font(.caption2.weight(.medium))
            .foregroundStyle(themeStore.current.accent)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(themeStore.current.accent.opacity(0.12), in: Capsule())
        }

        Spacer()

        Image(systemName: "chevron.right")
          .font(.caption.weight(.semibold))
          .foregroundStyle(themeStore.current.accent.opacity(0.6))
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 12)
      .background(themeStore.current.cardBackground(for: effectiveScheme))
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      .padding(.horizontal, 12)
      .padding(.bottom, 12)
    }
    .background(themeStore.current.cardBackground(for: effectiveScheme).opacity(0.6))
    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .stroke(themeStore.current.accent.opacity(0.2), lineWidth: 1)
    )
    .animation(.snappy, value: themeStore.current)
    .animation(.snappy, value: themeStore.colorMode)
  }

  // MARK: - Appearance Mode

  private var appearanceModeSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      sectionHeader("Appearance Mode", icon: "circle.lefthalf.filled")

      HStack(spacing: 10) {
        ForEach(AppColorMode.allCases) { mode in
          Button {
            withAnimation(.bouncy) { themeStore.colorMode = mode }
          } label: {
            VStack(spacing: 8) {
              // Mode illustration
              modeIllustration(mode)
                .frame(height: 70)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

              HStack(spacing: 4) {
                Image(systemName: mode.systemImage)
                  .font(.caption2)
                Text(mode.displayName)
                  .font(.caption.weight(.medium))
              }
              .foregroundStyle(
                themeStore.colorMode == mode
                  ? themeStore.current.accent
                  : .secondary
              )
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(
              RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(themeStore.current.cardBackground(for: effectiveScheme))
            )
            .overlay(
              RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                  themeStore.colorMode == mode
                    ? themeStore.current.accent
                    : Color.secondary.opacity(0.15),
                  lineWidth: themeStore.colorMode == mode ? 2 : 1
                )
            )
            .shadow(
              color: themeStore.colorMode == mode
                ? themeStore.current.accent.opacity(0.2)
                : .clear,
              radius: 6, y: 3
            )
          }
          .buttonStyle(.plain)
        }
      }
    }
  }

  @ViewBuilder
  private func modeIllustration(_ mode: AppColorMode) -> some View {
    let isDark = mode == .dark || (mode == .system && systemScheme == .dark)

    ZStack {
      LinearGradient(
        colors: isDark
          ? themeStore.current.darkGradient
          : themeStore.current.lightGradient,
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )

      VStack(spacing: 4) {
        // Simulated nav bar
        HStack {
          RoundedRectangle(cornerRadius: 3)
            .fill(isDark ? Color.white.opacity(0.6) : Color.black.opacity(0.5))
            .frame(width: 30, height: 5)
          Spacer()
          Circle()
            .fill(themeStore.current.accent)
            .frame(width: 8, height: 8)
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)

        // Simulated device image
        Image("JetKVMDevice")
          .resizable()
          .scaledToFit()
          .frame(height: 26)
          .saturation(0.7)

        // Simulated card
        RoundedRectangle(cornerRadius: 6)
          .fill(isDark ? themeStore.current.darkCardBackground : themeStore.current.lightCardBackground)
          .frame(height: 12)
          .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3)
              .fill(themeStore.current.accent.opacity(0.5))
              .frame(width: 16, height: 8)
              .padding(.leading, 4)
          }
          .padding(.horizontal, 8)

        Spacer()
      }
    }
  }

  // MARK: - Color Themes

  private var colorThemeSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      sectionHeader("Color Theme", icon: "paintpalette")

      LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
        ForEach(AppTheme.allCases) { theme in
          ThemeChipView(
            theme: theme,
            isSelected: themeStore.current == theme,
            colorScheme: effectiveScheme
          ) {
            withAnimation(.bouncy) { themeStore.current = theme }
          }
        }
      }
    }
  }

  private func sectionHeader(_ title: String, icon: String) -> some View {
    Label(title, systemImage: icon)
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.secondary)
  }
}

// MARK: - Theme Chip

struct ThemeChipView: View {
  let theme: AppTheme
  let isSelected: Bool
  let colorScheme: ColorScheme
  let onSelect: () -> Void

  var body: some View {
    Button(action: onSelect) {
      VStack(spacing: 0) {
        // Color swatch preview
        ZStack {
          LinearGradient(
            colors: theme.gradientColors(for: colorScheme),
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          )

          VStack(spacing: 3) {
            Spacer()
            HStack(spacing: 3) {
              ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 2)
                  .fill(theme.cardBackground(for: colorScheme).opacity(0.8))
                  .frame(height: 8)
              }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
          }

          // Accent dot
          Circle()
            .fill(theme.accent)
            .frame(width: 14, height: 14)
            .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 1))
            .offset(x: -4, y: -4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(8)
        }
        .frame(height: 72)

        // Label
        HStack(spacing: 4) {
          Text(theme.displayName)
            .font(.caption.weight(.medium))
            .foregroundStyle(.primary)
            .lineLimit(1)
          Spacer()
          if isSelected {
            Image(systemName: "checkmark.circle.fill")
              .font(.caption)
              .foregroundStyle(theme.accent)
          }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
      }
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .stroke(
            isSelected ? theme.accent : Color.secondary.opacity(0.15),
            lineWidth: isSelected ? 2 : 1
          )
      )
      .shadow(color: isSelected ? theme.accent.opacity(0.3) : .clear, radius: 6, y: 3)
    }
    .buttonStyle(.plain)
  }
}
