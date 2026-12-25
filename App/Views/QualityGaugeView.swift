import SwiftUI

/// A dial showing the stream quality the device is sending right now, which
/// sweeps to its new value as Ultra Performance adapts.
struct QualityGaugeView: View {
  /// Quality from 0 to 1.
  var quality: Double
  var color: Color
  var caption: String
  var size: CGFloat = 92

  /// The dial covers three quarters of a circle, open at the bottom.
  private static let sweep = 0.75

  var body: some View {
    let clamped = min(max(quality, 0), 1)
    let percent = Int((clamped * 100).rounded())

    ZStack {
      Circle()
        .trim(from: 0, to: Self.sweep)
        .stroke(color.opacity(0.15), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        .rotationEffect(.degrees(135))

      Circle()
        .trim(from: 0, to: Self.sweep * clamped)
        .stroke(
          AngularGradient(
            colors: [color.opacity(0.55), color],
            center: .center,
            startAngle: .degrees(0),
            endAngle: .degrees(360 * Self.sweep * clamped)
          ),
          style: StrokeStyle(lineWidth: 8, lineCap: .round)
        )
        .rotationEffect(.degrees(135))
        .shadow(color: color.opacity(0.45), radius: 6)

      VStack(spacing: 0) {
        Text("\(percent)%")
          .font(.system(size: size * 0.24, weight: .bold, design: .rounded).monospacedDigit())
          .contentTransition(.numericText(value: Double(percent)))
        Text(caption)
          .font(.system(size: size * 0.11, weight: .semibold))
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
      .padding(.horizontal, 10)
    }
    .frame(width: size, height: size)
    .animation(.spring(duration: 0.8, bounce: 0.25), value: clamped)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Stream quality")
    .accessibilityValue("\(percent) percent, \(caption)")
  }
}
