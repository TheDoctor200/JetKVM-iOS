import CoreGraphics
import Foundation

/// Pointer acceleration for trackpad mode, shaped like a Mac trackpad's: slow
/// finger movement is scaled down for precise aiming, and a quick swipe is
/// scaled up so the pointer crosses the screen in one stroke.
///
/// Speed is smoothed over the last few samples, so a single jittery touch
/// sample doesn't make the pointer jump.
struct PointerAcceleration {
  /// Gain at a crawl, below 1 so the pointer moves less than the finger.
  static let precisionGain: CGFloat = 0.55
  /// Gain for a fast swipe.
  static let maximumGain: CGFloat = 3.6
  /// Finger speeds, in points per second, where the curve starts to rise and
  /// where it reaches its top.
  static let rampStartSpeed: CGFloat = 50
  static let rampEndSpeed: CGFloat = 1_500
  /// How much each new sample counts toward the smoothed speed.
  static let smoothing: CGFloat = 0.45

  private(set) var smoothedSpeed: CGFloat = 0

  /// Starts afresh for a new touch.
  mutating func reset() {
    smoothedSpeed = 0
  }

  /// The multiplier for a finger movement of `delta` points that took `interval` seconds.
  mutating func gain(for delta: CGSize, interval: TimeInterval) -> CGFloat {
    // Touch samples arrive every 4–17 ms; anything far outside that is a
    // pause or a hiccup, not a speed.
    let seconds = CGFloat(min(max(interval, 1.0 / 240), 0.1))
    let speed = hypot(delta.width, delta.height) / seconds
    smoothedSpeed = smoothedSpeed == 0
      ? speed
      : smoothedSpeed + (speed - smoothedSpeed) * Self.smoothing
    return Self.gain(atSpeed: smoothedSpeed)
  }

  /// The curve itself: flat and precise when slow, an eased rise in between,
  /// flat again at the top so a flick stays controllable.
  static func gain(atSpeed speed: CGFloat) -> CGFloat {
    let progress = min(max((speed - rampStartSpeed) / (rampEndSpeed - rampStartSpeed), 0), 1)
    // Smoothstep keeps both ends of the ramp free of a noticeable kink.
    let eased = progress * progress * (3 - 2 * progress)
    return precisionGain + (maximumGain - precisionGain) * eased
  }
}

/// Keeps a two-finger scroll gliding after the fingers lift, slowing smoothly
/// to a stop, like scrolling on an iPhone or a Mac trackpad.
struct ScrollMomentum {
  /// Slower than this, in points per second, a lift just stops.
  static let minimumStartSpeed: CGFloat = 250
  /// The glide ends once it slows below this.
  static let stopSpeed: CGFloat = 30
  /// Time for the speed to fall to about a third; longer glides further.
  static let decayTime: TimeInterval = 0.32
  /// Fastest glide, so a hard flick doesn't scroll pages away.
  static let maximumSpeed: CGFloat = 4_000

  /// Current velocity in view points per second.
  private(set) var velocity: CGVector = .zero

  var isActive: Bool { velocity != .zero }

  /// Begins a glide from the fingers' velocity at lift. Returns false when
  /// they were moving too slowly to glide.
  @discardableResult
  mutating func start(with velocity: CGVector) -> Bool {
    let speed = hypot(velocity.dx, velocity.dy)
    guard speed >= Self.minimumStartSpeed else {
      stop()
      return false
    }
    let scale = min(1, Self.maximumSpeed / speed)
    self.velocity = CGVector(dx: velocity.dx * scale, dy: velocity.dy * scale)
    return true
  }

  mutating func stop() {
    velocity = .zero
  }

  /// Advances the glide by `interval` seconds and returns how far it moved.
  mutating func step(interval: TimeInterval) -> CGSize {
    guard isActive else { return .zero }
    let seconds = min(max(interval, 0), 0.05)
    let moved = CGSize(width: velocity.dx * seconds, height: velocity.dy * seconds)
    let decay = CGFloat(exp(-seconds / Self.decayTime))
    velocity = CGVector(dx: velocity.dx * decay, dy: velocity.dy * decay)
    if hypot(velocity.dx, velocity.dy) < Self.stopSpeed {
      stop()
    }
    return moved
  }
}

/// Recognizes a Mac-style "tap, then touch and drag": a touch that lands soon
/// after a tap, close to it, drags with the button held. If it lifts without
/// moving instead, it's a second click, which makes a double-click.
struct TapDragDetector {
  /// Time after a tap in which the next touch can begin a drag.
  static let window: TimeInterval = 0.3
  /// How far from the tap the next touch may land, in points.
  static let maximumDistance: CGFloat = 70

  private var lastTap: (time: TimeInterval, location: CGPoint)?

  /// Notes a tap that clicked.
  mutating func recordTap(at location: CGPoint, time: TimeInterval) {
    lastTap = (time, location)
  }

  mutating func clear() {
    lastTap = nil
  }

  /// Whether a touch landing now continues the last tap. Consumes the tap
  /// either way, so a touch only ever follows the tap just before it.
  mutating func touchBegan(at location: CGPoint, time: TimeInterval) -> Bool {
    defer { lastTap = nil }
    guard let lastTap else { return false }
    return time - lastTap.time <= Self.window
      && hypot(location.x - lastTap.location.x, location.y - lastTap.location.y) <= Self.maximumDistance
  }
}
