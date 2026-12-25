import SwiftUI
import UIKit

/// The app icons people can pick from in Settings.
enum AppIconChoice: String, CaseIterable, Identifiable {
  case classic
  case glass
  case midnight
  case daylight

  var id: Self { self }

  /// The alternate icon's name in the bundle; `nil` is the primary icon.
  var iconName: String? {
    switch self {
    case .classic: return nil
    case .glass: return "AppIcon-Glass"
    case .midnight: return "AppIcon-Midnight"
    case .daylight: return "AppIcon-Daylight"
    }
  }

  var title: String {
    switch self {
    case .classic: return "Classic"
    case .glass: return "Liquid Glass"
    case .midnight: return "Midnight"
    case .daylight: return "Daylight"
    }
  }

  var previewImageName: String { "IconPreview-\(rawValue.capitalized)" }

  init(iconName: String?) {
    self = Self.allCases.first { $0.iconName == iconName } ?? .classic
  }
}

/// A row of app icon tiles; tapping one switches the Home Screen icon.
struct AppIconPicker: View {
  let theme: AppTheme
  let colorScheme: ColorScheme
  let tint: Color

  @State private var selection = AppIconChoice(iconName: UIApplication.shared.alternateIconName)
  @State private var errorMessage: String?
  @Namespace private var ringNamespace

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      SettingsSectionHeader(title: "App Icon", systemImage: "app.badge", tint: tint)

      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 12) {
        ForEach(AppIconChoice.allCases) { choice in
          tile(for: choice)
        }
      }
      .padding(14)
      .background {
        ThemedCardBackground(theme: theme, colorScheme: colorScheme, cornerRadius: 20)
      }
      .sensoryFeedback(.selection, trigger: selection)

      Text(errorMessage ?? "Liquid Glass catches the light on iOS 26 and later. Every icon adapts to dark and tinted Home Screens.")
        .font(.caption)
        .foregroundStyle(errorMessage == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
        .padding(.horizontal, 4)
    }
  }

  private func tile(for choice: AppIconChoice) -> some View {
    let isSelected = selection == choice
    return Button {
      select(choice)
    } label: {
      VStack(spacing: 8) {
        Image(choice.previewImageName)
          .resizable()
          .interpolation(.high)
          .scaledToFit()
          .frame(width: 60, height: 60)
          .shadow(color: .black.opacity(isSelected ? 0.22 : 0.12), radius: isSelected ? 8 : 4, y: 3)
          .padding(5)
          .overlay {
            if isSelected {
              RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(tint, lineWidth: 2.5)
                .matchedGeometryEffect(id: "iconSelectionRing", in: ringNamespace)
            }
          }
          .overlay(alignment: .bottomTrailing) {
            if isSelected {
              Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, tint)
                .background(Circle().fill(.background).padding(2))
                .offset(x: 2, y: 2)
                .transition(.scale.combined(with: .opacity))
            }
          }
          .scaleEffect(isSelected ? 1.04 : 1)

        Text(choice.title)
          .font(.caption.weight(isSelected ? .semibold : .regular))
          .foregroundStyle(isSelected ? .primary : .secondary)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
      }
      .frame(maxWidth: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(SettingsTilePressStyle())
    .accessibilityLabel("\(choice.title) icon")
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
  }

  private func select(_ choice: AppIconChoice) {
    guard choice != selection else { return }
    let previous = selection
    withAnimation(.bouncy(duration: 0.4)) {
      selection = choice
      errorMessage = nil
    }
    Task { @MainActor in
      guard UIApplication.shared.supportsAlternateIcons else {
        revert(to: previous, message: "This device doesn't support changing the app icon.")
        return
      }
      do {
        try await UIApplication.shared.setAlternateIconName(choice.iconName)
      } catch {
        revert(to: previous, message: "Couldn't change the icon: \(error.localizedDescription)")
      }
    }
  }

  private func revert(to previous: AppIconChoice, message: String) {
    withAnimation(.bouncy(duration: 0.4)) {
      selection = previous
      errorMessage = message
    }
  }
}
