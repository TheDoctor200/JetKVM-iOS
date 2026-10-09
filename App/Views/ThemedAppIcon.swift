import SwiftUI

/// A compact, theme-colored version of the app's remote screen mark.
struct ThemedAppIcon: View {
  let theme: AppTheme
  var size: CGFloat = 52

  var body: some View {
    let u = size / 1024

    ZStack {
      LinearGradient(
        colors: theme.darkGradient,
        startPoint: .top,
        endPoint: .bottom
      )

      RoundedRectangle(cornerRadius: 92 * u, style: .continuous)
        .fill(theme.hasSheen
          ? AnyShapeStyle(LinearGradient(colors: theme.swatchColors.reversed(), startPoint: .topLeading, endPoint: .bottomTrailing))
          : AnyShapeStyle(theme.secondaryAccent))
        .shadow(color: theme.secondaryAccent.opacity(theme.hasSheen ? (theme == .dune ? 0.32 : 0.7) : 0), radius: 38 * u)
        .frame(width: 702 * u, height: 485 * u)
        .offset(y: -64.5 * u)
      RoundedRectangle(cornerRadius: 74 * u, style: .continuous)
        .fill(LinearGradient(colors: theme.swatchColors, startPoint: .topLeading, endPoint: .bottomTrailing))
        .frame(width: 660 * u, height: 443 * u)
        .offset(y: -64.5 * u)
      RoundedRectangle(cornerRadius: 48 * u, style: .continuous)
        .fill(theme.darkCardBackground)
        .frame(width: 578 * u, height: 358 * u)
        .offset(y: -65 * u)

      connectionPath(unit: u)
        .stroke(theme.secondaryAccent, style: StrokeStyle(lineWidth: 15 * u, lineCap: .round, lineJoin: .round))
        .frame(width: size, height: size)
      ForEach([CGPoint(x: 354, y: 422), CGPoint(x: 512, y: 471), CGPoint(x: 670, y: 422)], id: \.x) { point in
        Circle()
          .fill(Color(hex: theme == .dune ? "#FFF3D6" : "#C9EBFF"))
          .frame(width: 35 * u, height: 35 * u)
          .offset(x: (point.x - 512) * u, y: (point.y - 512) * u)
      }

      RoundedRectangle(cornerRadius: 16 * u, style: .continuous)
        .fill(LinearGradient(colors: theme.swatchColors, startPoint: .topLeading, endPoint: .bottomTrailing))
        .frame(width: 126 * u, height: 102 * u)
        .offset(y: 214 * u)
      Capsule()
        .fill(theme.secondaryAccent)
        .frame(width: 296 * u, height: 57 * u)
        .offset(y: 277.5 * u)
    }
    .overlay {
      if theme.hasSheen { ThemeSheen().opacity(theme == .dune ? 0.23 : 0.5) }
    }
    .frame(width: size, height: size)
    .clipShape(RoundedRectangle(cornerRadius: size * 0.224, style: .continuous))
    .accessibilityHidden(true)
  }

  private func connectionPath(unit u: CGFloat) -> Path {
    Path { path in
      path.move(to: CGPoint(x: 354 * u, y: 422 * u))
      path.addLine(to: CGPoint(x: 463 * u, y: 422 * u))
      path.addLine(to: CGPoint(x: 512 * u, y: 471 * u))
      path.addLine(to: CGPoint(x: 561 * u, y: 422 * u))
      path.addLine(to: CGPoint(x: 670 * u, y: 422 * u))
    }
  }
}
