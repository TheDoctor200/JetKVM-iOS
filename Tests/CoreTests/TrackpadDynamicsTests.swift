import CoreGraphics
import Foundation
import Testing
@testable import JetKVMCore

@Suite("Trackpad feel")
struct TrackpadDynamicsTests {
  @Test("Slow movement is precise, fast movement covers ground")
  func accelerationCurve() {
    let crawl = PointerAcceleration.gain(atSpeed: 20)
    let medium = PointerAcceleration.gain(atSpeed: 600)
    let flick = PointerAcceleration.gain(atSpeed: 3_000)
    #expect(crawl < 1)
    #expect(crawl == PointerAcceleration.precisionGain)
    #expect(medium > crawl && medium < flick)
    #expect(abs(flick - PointerAcceleration.maximumGain) < 0.0001)
  }

  @Test("The curve never dips as speed rises")
  func accelerationIsMonotonic() {
    var previous: CGFloat = 0
    for speed in stride(from: CGFloat(0), through: 2_000, by: 25) {
      let gain = PointerAcceleration.gain(atSpeed: speed)
      #expect(gain >= previous)
      previous = gain
    }
  }

  @Test("One jittery sample doesn't make the pointer jump")
  func speedIsSmoothed() {
    var acceleration = PointerAcceleration()
    for _ in 0..<10 {
      _ = acceleration.gain(for: CGSize(width: 1, height: 0), interval: 1.0 / 120)  // 120 pt/s
    }
    let spike = acceleration.gain(for: CGSize(width: 20, height: 0), interval: 1.0 / 120)  // 2 400 pt/s
    #expect(spike < PointerAcceleration.gain(atSpeed: 2_400))
    acceleration.reset()
    #expect(acceleration.smoothedSpeed == 0)
  }

  @Test("A flick glides, slows, and stops")
  func momentumDecays() {
    var momentum = ScrollMomentum()
    let started = momentum.start(with: CGVector(dx: 0, dy: -1_200))
    #expect(started)
    var travelled: CGFloat = 0
    var lastStep = CGFloat.infinity
    var frames = 0
    while momentum.isActive, frames < 600 {
      let step = abs(momentum.step(interval: 1.0 / 60).height)
      #expect(step <= lastStep)
      lastStep = step
      travelled += step
      frames += 1
    }
    #expect(!momentum.isActive)
    #expect(frames < 120)  // stops within two seconds
    #expect(travelled > 200 && travelled < 1_200 * ScrollMomentum.decayTime * 1.05)
  }

  @Test("A slow lift doesn't glide, and a hard flick is capped")
  func momentumThresholds() {
    var momentum = ScrollMomentum()
    let slowStarted = momentum.start(with: CGVector(dx: 0, dy: 100))
    #expect(!slowStarted)
    #expect(!momentum.isActive)
    let hardStarted = momentum.start(with: CGVector(dx: 0, dy: 20_000))
    #expect(hardStarted)
    #expect(abs(momentum.velocity.dy) <= ScrollMomentum.maximumSpeed + 0.001)
  }

  @Test("Tap, then touch soon and nearby, continues the tap")
  func tapDrag() {
    var detector = TapDragDetector()
    detector.recordTap(at: CGPoint(x: 100, y: 100), time: 10)
    let continues = detector.touchBegan(at: CGPoint(x: 110, y: 105), time: 10.2)
    #expect(continues)
    // Consumed: the next touch needs a new tap.
    let again = detector.touchBegan(at: CGPoint(x: 110, y: 105), time: 10.25)
    #expect(!again)

    detector.recordTap(at: CGPoint(x: 100, y: 100), time: 20)
    let late = detector.touchBegan(at: CGPoint(x: 100, y: 100), time: 20.5)
    #expect(!late)

    detector.recordTap(at: CGPoint(x: 100, y: 100), time: 30)
    let far = detector.touchBegan(at: CGPoint(x: 300, y: 100), time: 30.1)
    #expect(!far)
  }
}
