import SwiftUI

/// A quiet tint that lets the device and controls carry the visual hierarchy.
struct ThemeBackdrop: View {
  let theme: AppTheme
  let colorScheme: ColorScheme
  var isAnimated = true
  var intensity: Double = 1

  var body: some View {
    LinearGradient(
      colors: theme.gradientColors(for: colorScheme),
      startPoint: theme == .rainbow ? .topLeading : .top,
      endPoint: theme == .rainbow ? .bottomTrailing : .bottom
    )
    .overlay {
      if theme == .rainbow {
        RainbowGlow(colorScheme: colorScheme, intensity: intensity)
      } else if theme == .dune {
        DuneGlow(colorScheme: colorScheme, intensity: intensity)
      }
    }
    .overlay(alignment: .top) {
      theme.accent
        .opacity((colorScheme == .dark ? 0.055 : 0.035) * intensity)
        .frame(height: 220)
        .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom))
    }
    .overlay(alignment: .top) {
      // jetkvm.com's dot-grid texture, only across the top and fading out, so
      // it frames the page without sitting behind any text you read.
      DotGridPattern(
        color: colorScheme == .dark ? theme.secondaryAccent : theme.accent,
        spacing: 18,
        dotSize: 1.5,
        opacity: (colorScheme == .dark ? 0.16 : 0.12) * intensity
      )
      .frame(height: 300)
      .mask(LinearGradient(colors: [.white, .white.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom))
    }
    .allowsHitTesting(false)
  }
}

/// A standard content surface. Glass is reserved for floating controls.
struct ThemedCardBackground: View {
  let theme: AppTheme
  let colorScheme: ColorScheme
  var cornerRadius: CGFloat = 16
  var isHighlighted = false

  var body: some View {
    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
      .fill(theme.cardBackground(for: colorScheme))
      .overlay {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
          .strokeBorder(.primary.opacity(isHighlighted ? 0.16 : 0.07), lineWidth: 1)
      }
      .overlay {
        if theme.hasSheen {
          RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
              LinearGradient(colors: theme.swatchColors, startPoint: .topLeading, endPoint: .bottomTrailing),
              lineWidth: isHighlighted ? 1.5 : 1
            )
            .opacity(theme == .dune
              ? (colorScheme == .dark ? 0.35 : 0.26)
              : (colorScheme == .dark ? 0.65 : 0.4))
        }
      }
      .shadow(color: theme.secondaryAccent.opacity(theme.hasSheen ? (colorScheme == .dark ? 0.16 : 0.07) : 0), radius: 12, y: 0)
      .shadow(color: .black.opacity(colorScheme == .dark ? 0.12 : 0.04), radius: 8, y: 3)
  }
}

private struct DuneGlow: View {
  var colorScheme: ColorScheme
  var intensity: Double

  var body: some View {
    GeometryReader { geometry in
      RadialGradient(
        colors: [
          Color(hex: "#FFD992").opacity((colorScheme == .dark ? 0.18 : 0.28) * (0.6 + 0.4 * intensity)),
          .clear
        ],
        center: UnitPoint(x: 0.18, y: 0.08), startRadius: 0,
        endRadius: max(geometry.size.width, geometry.size.height * 0.6)
      )
      .overlay {
        LinearGradient(
          stops: [
            .init(color: Color(hex: "#FFF8E8").opacity(colorScheme == .dark ? 0.06 : 0.4), location: 0),
            .init(color: .clear, location: 0.42),
            .init(color: Color(hex: "#FFEBC6").opacity(colorScheme == .dark ? 0.025 : 0.1), location: 0.55),
            .init(color: .clear, location: 0.7)
          ],
          startPoint: .topLeading, endPoint: .bottomTrailing
        )
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// Broad, static pools of light give the spectrum depth without moving behind text.
private struct RainbowGlow: View {
  var colorScheme: ColorScheme
  var intensity: Double

  var body: some View {
    GeometryReader { geometry in
      let radius = max(geometry.size.width, geometry.size.height * 0.65)
      let strength = (colorScheme == .dark ? 0.42 : 0.23) * (0.55 + 0.45 * intensity)

      ZStack {
        RadialGradient(
          colors: [Color(hex: "#FF5A96").opacity(strength), .clear],
          center: UnitPoint(x: 0.02, y: 0.12), startRadius: 0, endRadius: radius * 0.8
        )
        RadialGradient(
          colors: [Color(hex: "#39DAD1").opacity(strength), .clear],
          center: UnitPoint(x: 1, y: 0.48), startRadius: 0, endRadius: radius * 0.7
        )
        RadialGradient(
          colors: [Color(hex: "#AC78FF").opacity(strength), .clear],
          center: UnitPoint(x: 0.15, y: 1), startRadius: 0, endRadius: radius * 0.75
        )
        LinearGradient(
          stops: [
            .init(color: .white.opacity(colorScheme == .dark ? 0.09 : 0.35), location: 0),
            .init(color: .clear, location: 0.38),
            .init(color: .white.opacity(colorScheme == .dark ? 0.035 : 0.12), location: 0.52),
            .init(color: .clear, location: 0.66)
          ],
          startPoint: .topLeading, endPoint: .bottomTrailing
        )
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// A narrow reflection across a colored badge, clipped by its host shape.
struct ThemeSheen: View {
  var body: some View {
    LinearGradient(
      stops: [
        .init(color: .white.opacity(0.35), location: 0),
        .init(color: .white.opacity(0.06), location: 0.3),
        .init(color: .white.opacity(0.32), location: 0.44),
        .init(color: .clear, location: 0.54),
        .init(color: .clear, location: 1)
      ],
      startPoint: .topLeading, endPoint: .bottomTrailing
    )
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

extension View {
  @ViewBuilder
  func floatingGlass<S: Shape>(in shape: S) -> some View {
    if #available(iOS 26.0, *) {
      glassEffect(.regular, in: shape)
    } else {
      background(.regularMaterial, in: shape)
    }
  }
}
