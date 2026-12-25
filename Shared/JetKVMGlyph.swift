import SwiftUI

/// The white symbol from JetKVM's logo, as one shape: a dot, a ring open at the
/// top, and a short arc in the opening. Drawn on a 24-point grid, so it fills
/// the middle half of its frame the way it sits inside the logo's square.
struct JetKVMGlyph: Shape {
  func path(in rect: CGRect) -> Path {
    let unit = min(rect.width, rect.height) / 24
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let radius = 5.05 * unit

    var arcs = Path()
    arcs.addArc(center: center, radius: radius,
                startAngle: .degrees(-20.2), endAngle: .degrees(200.2), clockwise: false)
    var top = Path()
    top.addArc(center: center, radius: radius,
               startAngle: .degrees(244.7), endAngle: .degrees(295.3), clockwise: false)
    arcs.addPath(top)

    var glyph = arcs.strokedPath(StrokeStyle(lineWidth: 1.895 * unit, lineCap: .round))
    let dot = 3.79 * unit
    glyph.addEllipse(in: CGRect(x: center.x - dot / 2, y: center.y - dot / 2, width: dot, height: dot))
    return glyph
  }
}
