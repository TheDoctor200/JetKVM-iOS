import CoreGraphics
import Foundation

/// Quarter-turn rotation applied to the remote screen inside the app.
///
/// This rotates only what this app draws. It does not touch the host computer's
/// display settings or the JetKVM's own front LCD.
enum ScreenRotation: Int, CaseIterable, Identifiable, Codable {
  case none = 0
  case quarter = 90
  case half = 180
  case threeQuarter = 270

  var id: Int { rawValue }

  var radians: CGFloat { CGFloat(rawValue) * .pi / 180 }

  /// True when width and height swap places on screen.
  var swapsAxes: Bool { self == .quarter || self == .threeQuarter }

  var next: ScreenRotation {
    switch self {
    case .none: return .quarter
    case .quarter: return .half
    case .half: return .threeQuarter
    case .threeQuarter: return .none
    }
  }

  var label: String { "\(rawValue)°" }

  var systemImage: String {
    self == .none ? "rotate.right" : "rotate.right.fill"
  }
}

/// How the remote screen is sized inside the viewport.
enum VideoFitMode: String, CaseIterable, Identifiable, Codable {
  /// Whole screen visible, letterboxed.
  case fit
  /// Fills the viewport edge to edge, cropping the overflow.
  case fill
  /// One remote pixel per device pixel, for the sharpest possible text.
  case actual

  var id: String { rawValue }

  var label: String {
    switch self {
    case .fit: return "Fit"
    case .fill: return "Fill"
    case .actual: return "1:1"
    }
  }

  var title: String {
    switch self {
    case .fit: return "Fit to Screen"
    case .fill: return "Fill Screen"
    case .actual: return "Actual Pixels"
    }
  }

  var systemImage: String {
    switch self {
    case .fit: return "rectangle.arrowtriangle.2.inward"
    case .fill: return "rectangle.arrowtriangle.2.outward"
    case .actual: return "1.magnifyingglass"
    }
  }

  var next: VideoFitMode {
    switch self {
    case .fit: return .fill
    case .fill: return .actual
    case .actual: return .fit
    }
  }
}

/// How touches drive the remote pointer.
enum PointerMode: String, CaseIterable, Identifiable, Codable {
  /// The cursor jumps to wherever you touch. Matches the emulated absolute tablet.
  case direct
  /// Dragging nudges the cursor like a laptop trackpad.
  case trackpad

  var id: String { rawValue }

  var label: String { self == .direct ? "Direct" : "Trackpad" }
  var systemImage: String { self == .direct ? "hand.point.up.left" : "rectangle.and.hand.point.up.left" }
}

/// Places the remote screen inside a viewport and converts viewport touches into
/// the 0...32767 absolute coordinates the emulated mouse expects.
///
/// The video view itself is never drawn rotated; it is laid out at `videoViewSize`
/// and then turned by `rotation`, so mapping a touch back is the inverse turn.
struct ScreenLayout: Equatable {
  var containerSize: CGSize
  var videoSize: CGSize
  var rotation: ScreenRotation
  var fitMode: VideoFitMode
  var zoom: CGFloat
  var offset: CGSize
  /// Device pixels per layout point, used by `.actual` to map one remote pixel
  /// onto one physical pixel.
  var pixelsPerPoint: CGFloat

  init(
    containerSize: CGSize,
    videoSize: CGSize,
    rotation: ScreenRotation = .none,
    fitMode: VideoFitMode = .fit,
    zoom: CGFloat = 1,
    offset: CGSize = .zero,
    pixelsPerPoint: CGFloat = 1
  ) {
    self.containerSize = containerSize
    self.videoSize = videoSize
    self.rotation = rotation
    self.fitMode = fitMode
    self.zoom = zoom
    self.offset = offset
    self.pixelsPerPoint = max(pixelsPerPoint, 1)
  }

  var isValid: Bool {
    containerSize.width > 0 && containerSize.height > 0
      && videoSize.width > 0 && videoSize.height > 0
  }

  /// Aspect ratio of the remote screen as the viewer sees it, after rotation.
  var displayedAspect: CGFloat {
    guard isValid else { return 16.0 / 9.0 }
    let aspect = videoSize.width / videoSize.height
    return rotation.swapsAxes ? 1 / aspect : aspect
  }

  /// Size of the rotated image on screen, before zoom.
  var baseDisplaySize: CGSize {
    guard isValid else { return containerSize }
    if fitMode == .actual {
      let width = videoSize.width / pixelsPerPoint
      let height = videoSize.height / pixelsPerPoint
      return rotation.swapsAxes ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }
    let containerAspect = containerSize.width / containerSize.height
    let aspect = displayedAspect
    // Fit touches the inside of the viewport, fill overflows it; which edge the
    // image spans flips between the two.
    let spansFullHeight = fitMode == .fit ? containerAspect > aspect : containerAspect < aspect

    if spansFullHeight {
      let height = containerSize.height
      return CGSize(width: height * aspect, height: height)
    }
    let width = containerSize.width
    return CGSize(width: width, height: width / aspect)
  }

  /// Size of the rotated image on screen including zoom.
  var displaySize: CGSize {
    let base = baseDisplaySize
    return CGSize(width: base.width * zoom, height: base.height * zoom)
  }

  /// Bounds the video view is given before its rotation transform is applied.
  var videoViewSize: CGSize {
    let displayed = displaySize
    return rotation.swapsAxes
      ? CGSize(width: displayed.height, height: displayed.width)
      : displayed
  }

  var center: CGPoint {
    CGPoint(
      x: containerSize.width / 2 + offset.width,
      y: containerSize.height / 2 + offset.height
    )
  }

  /// Converts a point in viewport coordinates to a 0...1 position on the remote
  /// screen, undoing pan, zoom, and rotation. Returns nil when the point falls
  /// outside the image, so taps on the letterbox do not move the cursor.
  func normalizedPoint(for point: CGPoint) -> CGPoint? {
    guard isValid else { return nil }
    let local = unrotatedPoint(for: point)
    let size = videoViewSize
    guard size.width > 0, size.height > 0 else { return nil }

    let x = (local.x + size.width / 2) / size.width
    let y = (local.y + size.height / 2) / size.height
    // A touch right on the edge can land a hair outside after the division, so
    // allow a sub-pixel slack and snap it back in.
    let slack: CGFloat = 0.0001
    guard (-slack...(1 + slack)).contains(x), (-slack...(1 + slack)).contains(y) else { return nil }
    return CGPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
  }

  /// Same as `normalizedPoint`, but clamped to the edges instead of returning nil.
  func clampedNormalizedPoint(for point: CGPoint) -> CGPoint {
    guard isValid else { return CGPoint(x: 0.5, y: 0.5) }
    let local = unrotatedPoint(for: point)
    let size = videoViewSize
    guard size.width > 0, size.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
    return CGPoint(
      x: min(max((local.x + size.width / 2) / size.width, 0), 1),
      y: min(max((local.y + size.height / 2) / size.height, 0), 1)
    )
  }

  /// Rotates a viewport delta into the remote screen's own axes, so trackpad drags
  /// still move the cursor the way the finger moved on screen.
  ///
  /// The quarter turns are written out rather than run through `sin`/`cos`, which
  /// return values like 1.2e-16 for a half turn and nudge exact edge touches just
  /// outside the image.
  func unrotatedDelta(_ delta: CGSize) -> CGSize {
    switch rotation {
    case .none:
      return delta
    case .quarter:
      return CGSize(width: delta.height, height: -delta.width)
    case .half:
      return CGSize(width: -delta.width, height: -delta.height)
    case .threeQuarter:
      return CGSize(width: -delta.height, height: delta.width)
    }
  }

  /// The inverse of `normalizedPoint`: where a 0...1 position on the remote
  /// screen appears in the viewport, after rotation, zoom, and pan.
  func viewPoint(forNormalized normalized: CGPoint) -> CGPoint {
    let size = videoViewSize
    let local = CGSize(
      width: (normalized.x - 0.5) * size.width,
      height: (normalized.y - 0.5) * size.height
    )
    let turned: CGSize
    switch rotation {
    case .none: turned = local
    case .quarter: turned = CGSize(width: -local.height, height: local.width)
    case .half: turned = CGSize(width: -local.width, height: -local.height)
    case .threeQuarter: turned = CGSize(width: local.height, height: -local.width)
    }
    let origin = center
    return CGPoint(x: origin.x + turned.width, y: origin.y + turned.height)
  }

  /// True when the picture is larger than the viewport, so there is room to pan.
  var canPan: Bool {
    let displayed = displaySize
    return displayed.width > containerSize.width + 0.5 || displayed.height > containerSize.height + 0.5
  }

  private func unrotatedPoint(for point: CGPoint) -> CGPoint {
    let origin = center
    let delta = CGSize(width: point.x - origin.x, height: point.y - origin.y)
    let rotated = unrotatedDelta(delta)
    return CGPoint(x: rotated.width, y: rotated.height)
  }

  /// Absolute HID coordinates for a normalized point.
  static func absoluteCoordinates(for normalized: CGPoint) -> (x: Int32, y: Int32) {
    let scale = CGFloat(ScreenLayout.absoluteMaximum)
    return (
      Int32((normalized.x * scale).rounded()),
      Int32((normalized.y * scale).rounded())
    )
  }

  /// Logical maximum declared by the firmware's absolute mouse HID descriptor.
  static let absoluteMaximum: Int32 = 32767

  /// Applies a drag to the pan offset and returns whatever the clamp absorbed, so
  /// a two-finger drag can pan a zoomed picture to its edge and then scroll.
  func panned(by translation: CGSize) -> (offset: CGSize, overflow: CGSize) {
    let proposed = CGSize(
      width: offset.width + translation.width,
      height: offset.height + translation.height
    )
    let clamped = clampedOffset(proposed)
    return (clamped, CGSize(width: proposed.width - clamped.width, height: proposed.height - clamped.height))
  }

  /// Offset that keeps the content under `anchor` in place while the zoom changes
  /// from `startZoom` (at `startOffset`) to this layout's `zoom`.
  func anchoredOffset(anchor: CGPoint, startZoom: CGFloat, startOffset: CGSize) -> CGSize {
    guard startZoom > 0 else { return clampedOffset(offset) }
    let factor = zoom / startZoom
    let anchorX = anchor.x - containerSize.width / 2
    let anchorY = anchor.y - containerSize.height / 2
    return clampedOffset(CGSize(
      width: anchorX - factor * (anchorX - startOffset.width),
      height: anchorY - factor * (anchorY - startOffset.height)
    ))
  }

  /// Limits panning so the image cannot be dragged completely off screen.
  func clampedOffset(_ proposed: CGSize) -> CGSize {
    let displayed = displaySize
    let maxX = max(0, (displayed.width - containerSize.width) / 2)
    let maxY = max(0, (displayed.height - containerSize.height) / 2)
    return CGSize(
      width: min(max(proposed.width, -maxX), maxX),
      height: min(max(proposed.height, -maxY), maxY)
    )
  }
}
