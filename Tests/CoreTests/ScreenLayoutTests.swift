import CoreGraphics
import Testing
@testable import JetKVMCore

/// The rotate button is only useful if a touch still lands where the user aimed,
/// so these cover the placement and the inverse mapping at every quarter turn.
@Suite("Screen layout and rotation")
struct ScreenLayoutTests {
  private let phone = CGSize(width: 400, height: 800)
  private let desktop = CGSize(width: 1920, height: 1080)

  private func layout(
    rotation: ScreenRotation = .none,
    fitMode: VideoFitMode = .fit,
    zoom: CGFloat = 1,
    offset: CGSize = .zero
  ) -> ScreenLayout {
    ScreenLayout(
      containerSize: phone,
      videoSize: desktop,
      rotation: rotation,
      fitMode: fitMode,
      zoom: zoom,
      offset: offset
    )
  }

  @Test("A 16:9 screen letterboxes inside a tall viewport")
  func fitUnrotated() {
    let size = layout().baseDisplaySize
    #expect(abs(size.width - 400) < 0.001)
    #expect(abs(size.height - 225) < 0.001)
  }

  @Test("Rotating a quarter turn swaps the displayed aspect and stays inside the width")
  func fitRotated() {
    let rotated = layout(rotation: .quarter)
    #expect(abs(rotated.displayedAspect - 9.0 / 16.0) < 0.001)
    // 9:16 is taller than the 1:2 viewport, so the width is what runs out first.
    let size = rotated.baseDisplaySize
    #expect(abs(size.width - 400) < 0.001)
    #expect(abs(size.height - 400 * 16.0 / 9.0) < 0.001)
    #expect(size.height <= 800)
  }

  @Test("The video view is laid out unrotated, so its bounds swap back")
  func videoViewSizeSwapsBack() {
    let size = layout(rotation: .quarter).videoViewSize
    #expect(abs(size.width - 400 * 16.0 / 9.0) < 0.001)
    #expect(abs(size.height - 400) < 0.001)
  }

  @Test("Fill mode covers the viewport instead of letterboxing")
  func fillCoversViewport() {
    let size = layout(fitMode: .fill).baseDisplaySize
    #expect(size.width >= phone.width - 0.001)
    #expect(size.height >= phone.height - 0.001)
  }

  @Test("The centre of the viewport is the centre of the screen at every rotation",
        arguments: ScreenRotation.allCases)
  func centreMapsToCentre(rotation: ScreenRotation) {
    let mapped = layout(rotation: rotation)
      .normalizedPoint(for: CGPoint(x: 200, y: 400))
    #expect(mapped != nil)
    #expect(abs((mapped?.x ?? 0) - 0.5) < 0.001)
    #expect(abs((mapped?.y ?? 0) - 0.5) < 0.001)
  }

  @Test("Unrotated, the top-left of the image maps to the origin of the screen")
  func topLeftUnrotated() {
    // The image is 400x225 centred in an 800pt-tall viewport.
    let mapped = layout().normalizedPoint(for: CGPoint(x: 0, y: 287.5))
    #expect(mapped != nil)
    #expect(abs((mapped?.x ?? 1) - 0) < 0.01)
    #expect(abs((mapped?.y ?? 1) - 0) < 0.01)
  }

  @Test("Turned 90° clockwise, the top-right corner on screen is the screen's origin")
  func topLeftRotatedQuarter() {
    // A 400x711 image centred in a 400x800 viewport, so its top-right is (400, 44.4).
    let mapped = layout(rotation: .quarter).normalizedPoint(for: CGPoint(x: 400, y: 44.5))
    #expect(mapped != nil)
    #expect(abs((mapped?.x ?? 1) - 0) < 0.01)
    #expect(abs((mapped?.y ?? 1) - 0) < 0.01)
  }

  @Test("Turned 180°, the corners swap diagonally")
  func halfTurnInvertsBothAxes() {
    let half = layout(rotation: .half)
    let top = half.normalizedPoint(for: CGPoint(x: 0, y: 287.5))
    #expect(top != nil)
    #expect(abs((top?.x ?? 0) - 1) < 0.01)
    #expect(abs((top?.y ?? 0) - 1) < 0.01)
  }

  @Test("Touches on the letterbox fall outside the screen and are ignored")
  func touchesOutsideTheImageReturnNil() {
    #expect(layout().normalizedPoint(for: CGPoint(x: 200, y: 10)) == nil)
  }

  @Test("Clamping keeps out-of-bounds touches on the nearest edge")
  func clampingStaysInRange() {
    let clamped = layout().clampedNormalizedPoint(for: CGPoint(x: -500, y: -500))
    #expect(clamped.x == 0)
    #expect(clamped.y == 0)
  }

  @Test("Panning the picture moves the mapping with it")
  func offsetShiftsMapping() {
    let shifted = layout(fitMode: .fill, zoom: 2, offset: CGSize(width: 40, height: 0))
    let centre = shifted.normalizedPoint(for: CGPoint(x: 240, y: 400))
    #expect(centre != nil)
    #expect(abs((centre?.x ?? 0) - 0.5) < 0.001)
  }

  @Test("A drag is rotated into the remote screen's own axes")
  func deltaFollowsRotation() {
    let rotated = layout(rotation: .quarter)
    // Dragging right on a screen turned 90° clockwise moves the pointer down.
    let delta = rotated.unrotatedDelta(CGSize(width: 10, height: 0))
    #expect(abs(delta.width) < 0.001)
    #expect(abs(delta.height - (-10)) < 0.001)
  }

  @Test("Normalized points scale to the firmware's absolute range")
  func absoluteCoordinates() {
    #expect(ScreenLayout.absoluteCoordinates(for: CGPoint(x: 0, y: 0)) == (0, 0))
    #expect(ScreenLayout.absoluteCoordinates(for: CGPoint(x: 1, y: 1)) == (32767, 32767))
    let middle = ScreenLayout.absoluteCoordinates(for: CGPoint(x: 0.5, y: 0.5))
    #expect(middle.x == 16384 || middle.x == 16383)
  }

  @Test("Panning is clamped so the picture cannot be dragged off screen")
  func offsetIsClamped() {
    let zoomed = layout(fitMode: .fill, zoom: 2)
    let clamped = zoomed.clampedOffset(CGSize(width: 10_000, height: 10_000))
    let displayed = zoomed.displaySize
    #expect(clamped.width <= (displayed.width - phone.width) / 2 + 0.001)
    #expect(clamped.height <= (displayed.height - phone.height) / 2 + 0.001)
  }

  @Test("A viewport with no size yields no mapping rather than a divide by zero")
  func degenerateLayout() {
    let empty = ScreenLayout(containerSize: .zero, videoSize: desktop)
    #expect(!empty.isValid)
    #expect(empty.normalizedPoint(for: .zero) == nil)
  }

  @Test("Rotation cycles through all four quarter turns")
  func rotationCycles() {
    var rotation = ScreenRotation.none
    rotation = rotation.next
    #expect(rotation == .quarter)
    rotation = rotation.next
    #expect(rotation == .half)
    rotation = rotation.next
    #expect(rotation == .threeQuarter)
    rotation = rotation.next
    #expect(rotation == .none)
  }

  @Test("A 4:3 source is not forced into a 16:9 box")
  func nonWidescreenSource() {
    let layout = ScreenLayout(
      containerSize: CGSize(width: 400, height: 800),
      videoSize: CGSize(width: 1024, height: 768)
    )
    let size = layout.baseDisplaySize
    #expect(abs(size.width - 400) < 0.001)
    #expect(abs(size.height - 300) < 0.001)
  }
}
