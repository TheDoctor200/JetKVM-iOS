import SwiftUI

/// JetKVM's logo mark, as on jetkvm.com: a rounded blue square holding a
/// white dot, a ring open at the top, and a short arc above it.
///
/// Drawn from the published 24-point SVG so it stays sharp at any size.
/// `isBroadcasting` makes the arcs pulse outward like a live signal.
struct JetKVMLogoMark: View {
  var size: CGFloat = 58
  /// The square's colour; JetKVM blue unless a theme supplies its own.
  var fill: AnyShapeStyle = AnyShapeStyle(Color(hex: "#1D4ED8"))
  var isBroadcasting = false

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let unit = size / 24

    ZStack {
      RoundedRectangle(cornerRadius: 6 * unit, style: .continuous)
        .fill(fill)
        .overlay {
          // A soft top light, like the glossy mark on the site's header.
          RoundedRectangle(cornerRadius: 6 * unit, style: .continuous)
            .fill(LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .top, endPoint: .center))
        }

      TimelineView(.animation(minimumInterval: 1 / 30, paused: !isBroadcasting || reduceMotion)) { context in
        let phase = isBroadcasting && !reduceMotion
          ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
          : 1
        glyph(unit: unit, phase: phase)
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }

  /// The white symbol. `phase` from 0 to 1 sweeps a brighter band out from the
  /// dot to the outer arc; 1 is the plain mark.
  private func glyph(unit: CGFloat, phase: Double) -> some View {
    let center = CGPoint(x: 12 * unit, y: 12 * unit)
    let stroke = StrokeStyle(lineWidth: 1.895 * unit, lineCap: .round)
    let pulse = { (offset: Double) -> Double in
      guard phase < 1 else { return 1 }
      let distance = abs(phase - offset)
      return 0.55 + 0.45 * max(0, 1 - distance * 3)
    }

    return ZStack {
      Circle()
        .fill(.white)
        .frame(width: 3.79 * unit, height: 3.79 * unit)
        .position(center)
        .opacity(pulse(0.15))

      // The ring: open at the top, from about 20° above each side.
      Path { path in
        path.addArc(center: center, radius: 5.05 * unit,
                    startAngle: .degrees(-20.2), endAngle: .degrees(200.2), clockwise: false)
      }
      .stroke(.white, style: stroke)
      .opacity(pulse(0.5))

      // The short arc in the ring's opening.
      Path { path in
        path.addArc(center: center, radius: 5.05 * unit,
                    startAngle: .degrees(244.7), endAngle: .degrees(295.3), clockwise: false)
      }
      .stroke(.white, style: stroke)
      .opacity(pulse(0.85))
    }
    .frame(width: 24 * unit, height: 24 * unit)
  }
}
