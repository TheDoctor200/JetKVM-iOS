import SwiftUI

/// A fine, evenly spaced dot grid: the quiet engineering-paper texture behind
/// JetKVM's site sections. Purely decorative.
struct DotGridPattern: View {
  var color: Color
  var spacing: CGFloat = 14
  var dotSize: CGFloat = 1.6
  var opacity: Double = 0.22

  var body: some View {
    Canvas { context, size in
      let dot = CGSize(width: dotSize, height: dotSize)
      var y = spacing / 2
      while y < size.height {
        var x = spacing / 2
        while x < size.width {
          context.fill(
            Path(ellipseIn: CGRect(origin: CGPoint(x: x - dotSize / 2, y: y - dotSize / 2), size: dot)),
            with: .color(color)
          )
          x += spacing
        }
        y += spacing
      }
    }
    .opacity(opacity)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
