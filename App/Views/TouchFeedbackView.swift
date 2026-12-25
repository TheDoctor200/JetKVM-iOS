import UIKit

/// Draws what a touch did on the remote screen: a ripple for each click and a
/// filling ring while a press is held, so a click that lands under a finger (or
/// at the trackpad cursor) is still visible.
///
/// It never takes touches; it sits above the video purely as decoration.
final class TouchFeedbackView: UIView {
  enum Ripple {
    case primary
    case secondary
    case middle
  }

  private var holdTrack: CAShapeLayer?
  private var holdProgress: CAShapeLayer?
  private var pointerDot: CAShapeLayer?
  private var pointerFadeWork: DispatchWorkItem?

  private static let rippleRadius: CGFloat = 22
  private static let holdRadius: CGFloat = 30

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    backgroundColor = .clear
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    isUserInteractionEnabled = false
    backgroundColor = .clear
  }

  // MARK: - Ripples

  /// An expanding, fading ring. Secondary clicks show two rings, middle clicks three,
  /// echoing the number of fingers that make them.
  func ripple(at point: CGPoint, kind: Ripple) {
    let count: Int
    switch kind {
    case .primary: count = 1
    case .secondary: count = 2
    case .middle: count = 3
    }
    for index in 0..<count {
      addRipple(at: point, delay: Double(index) * 0.08, filled: index == 0)
    }
  }

  private func addRipple(at point: CGPoint, delay: CFTimeInterval, filled: Bool) {
    let radius = Self.rippleRadius
    let ring = CAShapeLayer()
    ring.path = UIBezierPath(
      ovalIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)
    ).cgPath
    ring.position = point
    ring.fillColor = filled ? tintColor.withAlphaComponent(0.28).cgColor : UIColor.clear.cgColor
    ring.strokeColor = UIColor.white.withAlphaComponent(0.9).cgColor
    ring.lineWidth = 1.5
    ring.opacity = 0
    ring.shadowColor = UIColor.black.cgColor
    ring.shadowOpacity = 0.35
    ring.shadowRadius = 3
    ring.shadowOffset = .zero
    layer.addSublayer(ring)

    let scale = CABasicAnimation(keyPath: "transform.scale")
    scale.fromValue = 0.35
    scale.toValue = 1.55

    let fade = CAKeyframeAnimation(keyPath: "opacity")
    fade.values = [0, 1, 0]
    fade.keyTimes = [0, 0.15, 1]

    let group = CAAnimationGroup()
    group.animations = [scale, fade]
    group.duration = 0.5
    group.beginTime = CACurrentMediaTime() + delay
    group.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)
    group.fillMode = .backwards
    group.isRemovedOnCompletion = false

    CATransaction.begin()
    CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
    ring.add(group, forKey: "ripple")
    CATransaction.commit()
  }

  // MARK: - Hold ring

  /// Starts a ring that fills over `duration`, after a short `delay` so quick taps
  /// never flash it.
  func beginHold(at point: CGPoint, delay: TimeInterval, duration: TimeInterval) {
    endHold(animated: false)

    let radius = Self.holdRadius
    let path = UIBezierPath(
      arcCenter: .zero,
      radius: radius,
      startAngle: -.pi / 2,
      endAngle: .pi * 1.5,
      clockwise: true
    ).cgPath

    let track = CAShapeLayer()
    track.path = path
    track.position = point
    track.fillColor = UIColor.black.withAlphaComponent(0.18).cgColor
    track.strokeColor = UIColor.white.withAlphaComponent(0.3).cgColor
    track.lineWidth = 3
    track.opacity = 0

    let progress = CAShapeLayer()
    progress.path = path
    progress.position = point
    progress.fillColor = UIColor.clear.cgColor
    progress.strokeColor = tintColor.cgColor
    progress.lineWidth = 3
    progress.lineCap = .round
    progress.strokeEnd = 0

    layer.addSublayer(track)
    layer.addSublayer(progress)
    holdTrack = track
    holdProgress = progress

    let start = CACurrentMediaTime() + delay

    let appear = CABasicAnimation(keyPath: "opacity")
    appear.fromValue = 0
    appear.toValue = 1
    appear.duration = 0.12
    appear.beginTime = start
    appear.fillMode = .forwards
    appear.isRemovedOnCompletion = false
    track.add(appear, forKey: "appear")

    let fill = CABasicAnimation(keyPath: "strokeEnd")
    fill.fromValue = 0
    fill.toValue = 1
    fill.duration = max(duration - delay, 0.05)
    fill.beginTime = start
    fill.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    fill.fillMode = .forwards
    fill.isRemovedOnCompletion = false
    progress.add(fill, forKey: "fill")
  }

  /// The hold has engaged: the ring pops and stays full.
  func armHold() {
    guard let track = holdTrack, let progress = holdProgress else { return }
    track.removeAnimation(forKey: "appear")
    track.opacity = 1
    progress.removeAnimation(forKey: "fill")
    progress.strokeEnd = 1
    track.fillColor = tintColor.withAlphaComponent(0.22).cgColor

    let pop = CASpringAnimation(keyPath: "transform.scale")
    pop.fromValue = 0.82
    pop.toValue = 1
    pop.damping = 9
    pop.initialVelocity = 6
    pop.duration = pop.settlingDuration
    track.add(pop, forKey: "pop")
    progress.add(pop, forKey: "pop")
  }

  func moveHold(to point: CGPoint) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    holdTrack?.position = point
    holdProgress?.position = point
    CATransaction.commit()
  }

  func endHold(animated: Bool = true) {
    let layers = [holdTrack, holdProgress].compactMap { $0 }
    holdTrack = nil
    holdProgress = nil
    guard animated else {
      layers.forEach { $0.removeFromSuperlayer() }
      return
    }
    for layer in layers {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
      fade.toValue = 0
      fade.duration = 0.18
      layer.opacity = 0
      CATransaction.begin()
      CATransaction.setCompletionBlock { layer.removeFromSuperlayer() }
      layer.add(fade, forKey: "fade")
      CATransaction.commit()
    }
  }

  // MARK: - Pointer dot

  /// A small ring where trackpad mode has put the cursor, drawn at once so the
  /// pointer feels attached to your finger even before the video catches up.
  /// It fades away when the finger rests.
  func showPointer(at point: CGPoint, pressed: Bool = false) {
    pointerFadeWork?.cancel()
    let dot = pointerDot ?? makePointerDot()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    dot.position = point
    dot.removeAnimation(forKey: "fade")
    dot.opacity = 1
    dot.setAffineTransform(pressed ? CGAffineTransform(scaleX: 0.8, y: 0.8) : .identity)
    dot.fillColor = tintColor.withAlphaComponent(pressed ? 0.55 : 0.22).cgColor
    CATransaction.commit()
  }

  /// Fades the pointer ring after `delay` seconds without movement.
  func hidePointer(after delay: TimeInterval = 0.7) {
    pointerFadeWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let dot = self?.pointerDot else { return }
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = dot.presentation()?.opacity ?? dot.opacity
      fade.toValue = 0
      fade.duration = 0.3
      dot.opacity = 0
      dot.add(fade, forKey: "fade")
    }
    pointerFadeWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }

  private func makePointerDot() -> CAShapeLayer {
    let radius: CGFloat = 9
    let dot = CAShapeLayer()
    dot.path = UIBezierPath(ovalIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)).cgPath
    dot.strokeColor = UIColor.white.withAlphaComponent(0.95).cgColor
    dot.lineWidth = 1.5
    dot.shadowColor = UIColor.black.cgColor
    dot.shadowOpacity = 0.45
    dot.shadowRadius = 2.5
    dot.shadowOffset = .zero
    dot.opacity = 0
    layer.addSublayer(dot)
    pointerDot = dot
    return dot
  }
}
