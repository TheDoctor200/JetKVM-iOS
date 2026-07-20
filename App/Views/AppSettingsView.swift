import SwiftUI

struct AppSettingsView: View {
  @Bindable var themeStore: ThemeStore
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 28) {
          // Header
          VStack(spacing: 10) {
            Image(systemName: "display")
              .font(.system(size: 44, weight: .thin))
              .foregroundStyle(themeStore.current.accent)
            Text("Appearance")
              .font(.title2.weight(.bold))
            Text("Choose a theme for JetKVM.")
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
          .padding(.top, 24)

          // Theme grid
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
            ForEach(AppTheme.allCases) { theme in
              ThemeCardView(theme: theme, isSelected: themeStore.current == theme) {
                withAnimation(.bouncy) { themeStore.current = theme }
              }
            }
          }
          .padding(.horizontal, 16)

          // Current theme description
          VStack(spacing: 8) {
            Text("Active: \(themeStore.current.displayName)")
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(.primary)
          }
          .padding()
          .frame(maxWidth: .infinity)
          .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
          .padding(.horizontal, 16)

          Spacer(minLength: 20)
        }
      }
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    .preferredColorScheme(themeStore.current.preferredColorScheme)
    .tint(themeStore.current.accent)
  }
}

struct ThemeCardView: View {
  let theme: AppTheme
  let isSelected: Bool
  let onSelect: () -> Void

  var body: some View {
    Button(action: onSelect) {
      VStack(spacing: 0) {
        // Preview panel
        ZStack {
          LinearGradient(
            colors: theme.gradientColors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          )

          VStack(spacing: 6) {
            // Simulated toolbar bar
            HStack {
              Circle().fill(.white.opacity(0.3)).frame(width: 6, height: 6)
              Circle().fill(.white.opacity(0.2)).frame(width: 6, height: 6)
              Spacer()
              RoundedRectangle(cornerRadius: 3).fill(theme.accent.opacity(0.7)).frame(width: 20, height: 6)
            }
            .padding(.horizontal, 8)

            // Simulated device card
            RoundedRectangle(cornerRadius: 6)
              .fill(theme.cardBackground.opacity(0.8))
              .frame(height: 28)
              .overlay(alignment: .leading) {
                HStack(spacing: 4) {
                  RoundedRectangle(cornerRadius: 3)
                    .fill(theme.accent.opacity(0.6))
                    .frame(width: 16, height: 16)
                  VStack(alignment: .leading, spacing: 2) {
                    RoundedRectangle(cornerRadius: 2).fill(.white.opacity(0.5)).frame(width: 40, height: 4)
                    RoundedRectangle(cornerRadius: 2).fill(theme.accent.opacity(0.4)).frame(width: 28, height: 3)
                  }
                }
                .padding(.horizontal, 6)
              }
              .padding(.horizontal, 8)

            // Simulated second card
            RoundedRectangle(cornerRadius: 6)
              .fill(theme.cardBackground.opacity(0.5))
              .frame(height: 20)
              .padding(.horizontal, 8)
          }
          .padding(.vertical, 10)
        }
        .frame(height: 110)

        // Label
        HStack {
          Text(theme.displayName)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
          Spacer()
          if isSelected {
            Image(systemName: "checkmark.circle.fill")
              .foregroundStyle(theme.accent)
          }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
      }
      .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .stroke(isSelected ? theme.accent : Color.secondary.opacity(0.2), lineWidth: isSelected ? 2 : 1)
      )
      .shadow(color: isSelected ? theme.accent.opacity(0.3) : .clear, radius: 8, y: 4)
    }
    .buttonStyle(.plain)
  }
}
