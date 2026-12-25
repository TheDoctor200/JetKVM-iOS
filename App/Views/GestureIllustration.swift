import SwiftUI

/// A small looping animation of fingertips performing a gesture, drawn rather
/// than filmed so it follows the app's tint and stays crisp at any size.
struct GestureIllustration: View {
  enum Kind {
    case tap
    case hold
    case holdDrag
    case drag
    case twoFingerTap
    case twoFingerDoubleTap
    case twoFingerScroll
    case pinch
    case threeFingerTap
    case threeFingerSwipe
    case threeFingerSwipeUp
  }

  let kind: Kind
  var tint: Color = .accentColor
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let cycle: TimeInterval = 2.2

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
      let time = context.date.timeIntervalSinceReferenceDate
      let progress = reduceMotion ? 0.32 : time.truncatingRemainder(dividingBy: Self.cycle) / Self.cycle
      Canvas { canvas, size in
        draw(in: &canvas, size: size, t: progress)
      }
    }
    .frame(width: 60, height: 60)
    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .accessibilityHidden(true)
  }

  // MARK: - Choreography

  private func draw(in canvas: inout GraphicsContext, size: CGSize, t: Double) {
    let mid = CGPoint(x: size.width / 2, y: size.height / 2)
    let visible = fade(t, in: 0.04, out: 0.86)

    switch kind {
    case .tap:
      fingers([mid], pressed: within(t, 0.2, 0.32), opacity: visible, in: &canvas)
      ripple(at: mid, progress: phase(t, 0.3, 0.7), rings: 1, in: &canvas)

    case .hold:
      let pressed = within(t, 0.12, 0.74)
      fingers([mid], pressed: pressed, opacity: visible, in: &canvas)
      if pressed { ring(at: mid, progress: phase(t, 0.16, 0.5), in: &canvas) }
      ripple(at: mid, progress: phase(t, 0.74, 1), rings: 2, in: &canvas)

    case .holdDrag:
      let move = ease(phase(t, 0.48, 0.82))
      let point = CGPoint(x: mid.x - 12 + 24 * move, y: mid.y + 8 - 16 * move)
      let pressed = within(t, 0.1, 0.86)
      fingers([point], pressed: pressed, opacity: visible, in: &canvas)
      if pressed { ring(at: point, progress: phase(t, 0.14, 0.44), in: &canvas) }

    case .drag:
      let move = ease(phase(t, 0.12, 0.8))
      let point = CGPoint(x: mid.x - 16 + 32 * move, y: mid.y + 6 * sin(move * .pi * 2))
      fingers([point], pressed: false, opacity: visible, in: &canvas)
      trail(from: CGPoint(x: mid.x - 16, y: mid.y), to: point, in: &canvas)

    case .twoFingerTap:
      let points = spread(mid, count: 2, gap: 13)
      fingers(points, pressed: within(t, 0.2, 0.32), opacity: visible, in: &canvas)
      ripple(at: mid, progress: phase(t, 0.3, 0.72), rings: 2, in: &canvas)

    case .twoFingerDoubleTap:
      let points = spread(mid, count: 2, gap: 13)
      let pressed = within(t, 0.16, 0.24) || within(t, 0.36, 0.44)
      fingers(points, pressed: pressed, opacity: visible, in: &canvas)
      ripple(at: mid, progress: phase(t, 0.44, 0.8), rings: 1, in: &canvas)

    case .twoFingerScroll:
      let move = ease(phase(t, 0.12, 0.72))
      let center = CGPoint(x: mid.x, y: mid.y + 12 - 24 * move)
      fingers(spread(center, count: 2, gap: 13), pressed: false, opacity: visible, in: &canvas)

    case .pinch:
      let open = ease(phase(t, 0.12, 0.7))
      let gap = 8 + 22 * open
      let offset = gap / 2 / sqrt(2)
      let points = [
        CGPoint(x: mid.x - offset, y: mid.y + offset),
        CGPoint(x: mid.x + offset, y: mid.y - offset)
      ]
      fingers(points, pressed: false, opacity: visible, in: &canvas)

    case .threeFingerTap:
      fingers(spread(mid, count: 3, gap: 11), pressed: within(t, 0.2, 0.32), opacity: visible, in: &canvas)
      ripple(at: mid, progress: phase(t, 0.3, 0.74), rings: 3, in: &canvas)

    case .threeFingerSwipe:
      let move = ease(phase(t, 0.14, 0.7))
      let center = CGPoint(x: mid.x + 13 - 26 * move, y: mid.y)
      fingers(spread(center, count: 3, gap: 11, vertical: true), pressed: false, opacity: visible, in: &canvas)

    case .threeFingerSwipeUp:
      let move = ease(phase(t, 0.14, 0.7))
      let center = CGPoint(x: mid.x, y: mid.y + 13 - 26 * move)
      fingers(spread(center, count: 3, gap: 11), pressed: false, opacity: visible, in: &canvas)
    }
  }

  // MARK: - Drawing

  private func fingers(_ points: [CGPoint], pressed: Bool, opacity: Double, in canvas: inout GraphicsContext) {
    let radius: CGFloat = pressed ? 6 : 7
    for point in points {
      let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
      let path = Path(ellipseIn: rect)
      canvas.fill(path, with: .color(pressed ? tint.opacity(0.85 * opacity) : Color.white.opacity(0.9 * opacity)))
      canvas.stroke(path, with: .color(tint.opacity(opacity)), lineWidth: 1.5)
    }
  }

  private func ripple(at point: CGPoint, progress: Double, rings: Int, in canvas: inout GraphicsContext) {
    guard progress > 0, progress < 1 else { return }
    for index in 0..<rings {
      let local = progress - Double(index) * 0.12
      guard local > 0 else { continue }
      let radius = 8 + 18 * local
      let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
      canvas.stroke(Path(ellipseIn: rect), with: .color(tint.opacity((1 - local) * 0.9)), lineWidth: 1.5)
    }
  }

  private func ring(at point: CGPoint, progress: Double, in canvas: inout GraphicsContext) {
    guard progress > 0 else { return }
    var arc = Path()
    arc.addArc(
      center: point,
      radius: 12,
      startAngle: .degrees(-90),
      endAngle: .degrees(-90 + 360 * min(progress, 1)),
      clockwise: false
    )
    canvas.stroke(arc, with: .color(tint), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
  }

  private func trail(from start: CGPoint, to end: CGPoint, in canvas: inout GraphicsContext) {
    var path = Path()
    path.move(to: start)
    path.addLine(to: end)
    canvas.stroke(path, with: .color(tint.opacity(0.35)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 4]))
  }

  // MARK: - Timing helpers

  private func spread(_ center: CGPoint, count: Int, gap: CGFloat, vertical: Bool = false) -> [CGPoint] {
    let start = -gap * CGFloat(count - 1) / 2
    return (0..<count).map { index in
      let shift = start + gap * CGFloat(index)
      return vertical
        ? CGPoint(x: center.x, y: center.y + shift)
        : CGPoint(x: center.x + shift, y: center.y)
    }
  }

  private func phase(_ t: Double, _ start: Double, _ end: Double) -> Double {
    min(max((t - start) / (end - start), 0), 1)
  }

  private func within(_ t: Double, _ start: Double, _ end: Double) -> Bool {
    t >= start && t <= end
  }

  private func fade(_ t: Double, in start: Double, out end: Double) -> Double {
    if t < start { return t / start }
    if t > end { return max(0, 1 - (t - end) / (1 - end)) }
    return 1
  }

  private func ease(_ value: Double) -> Double {
    value < 0.5 ? 2 * value * value : 1 - pow(-2 * value + 2, 2) / 2
  }
}
