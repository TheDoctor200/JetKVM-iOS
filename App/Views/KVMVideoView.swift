import SwiftUI
import UIKit
import WebRTC

/// The remote screen, rendered full-bleed with rotation, zoom, and touch input.
struct KVMVideoView: UIViewRepresentable {
  let session: KVMSession
  let preferences: ViewerPreferences
  @Binding var isPanZoomMode: Bool
  var isGamepadActive: Bool = false
  var onInteraction: () -> Void

  func makeUIView(context: Context) -> KVMScreenView {
    let view = KVMScreenView()
    view.backgroundColor = .black
    view.onInteraction = onInteraction
    view.input = session.manager
    view.isGamepadActive = isGamepadActive
    return view
  }

  func updateUIView(_ uiView: KVMScreenView, context: Context) {
    uiView.onInteraction = onInteraction
    uiView.input = session.manager
    uiView.isPanZoomMode = isPanZoomMode
    uiView.isGamepadActive = isGamepadActive
    uiView.pointerMode = preferences.pointerMode
    uiView.apply(rotation: preferences.rotation, fitMode: preferences.fitMode)
    uiView.attach(track: session.manager.videoTrack)

    let state = session.manager.videoState
    if state.width > 0, state.height > 0 {
      uiView.reportedVideoSize = CGSize(width: state.width, height: state.height)
    }
  }

  static func dismantleUIView(_ uiView: KVMScreenView, coordinator: ()) {
    uiView.attach(track: nil)
  }
}

/// Hosts the Metal video renderer and translates touches into HID reports.
///
/// The renderer is laid out at the remote screen's own aspect ratio and then turned
/// with a transform, so `ScreenLayout` can map any touch straight back through the
/// same rotation.
final class KVMScreenView: UIView, UIGestureRecognizerDelegate {
  var onInteraction: (() -> Void)?
  weak var input: WebRTCManager?
  var isGamepadActive = false

  var isPanZoomMode = false {
    didSet { guard isPanZoomMode != oldValue else { return }; updateGestureAvailability() }
  }
  var pointerMode: PointerMode = .direct

  /// Resolution reported by the device, which is authoritative for aspect ratio.
  var reportedVideoSize: CGSize? {
    didSet { guard reportedVideoSize != oldValue else { return }; setNeedsLayout() }
  }

  /// Plain view that carries the size, position, and rotation.
  ///
  /// `RTCMTLVideoView` derives its Metal drawable size from its own frame during
  /// `layoutSubviews`, so assigning that frame by hand from inside an Auto Layout
  /// host (which is what SwiftUI gives us) leaves it fighting the layout engine and
  /// it can end up with a zero-sized drawable that never paints — a live view
  /// receiving frames and showing nothing. Keeping it pinned to a wrapper with
  /// constraints, and transforming the wrapper instead, is the arrangement the
  /// WebRTC SDK expects.
  private let videoContainer = UIView(frame: .zero)
  private let videoView = SampleBufferVideoView(frame: .zero)
  private var attachedTrack: RTCVideoTrack?
  private var renderedVideoSize: CGSize?
  /// Counts frames on their way into the Metal view so a drawing problem can be
  /// told apart from a media problem.
  private var countingRenderer: FrameCountingRenderer?

  private var rotation: ScreenRotation = .none
  private var fitMode: VideoFitMode = .fit
  private var zoom: CGFloat = 1
  private var offset: CGSize = .zero

  /// Normalized cursor position, kept so trackpad mode has somewhere to move from.
  private var cursor = CGPoint(x: 0.5, y: 0.5)
  private var heldButtons: HIDService.MouseButton = []
  private var scrollAccumulator: CGFloat = 0
  private var zoomAtPinchStart: CGFloat = 1
  private var offsetAtPanStart: CGSize = .zero

  /// State for the single-finger touch, tracked by hand instead of composed from
  /// competing gesture recognizers. A `UILongPressGestureRecognizer` with a real
  /// `minimumPressDuration`, combined with `require(toFail:)` on the tap and pan
  /// recognizers, forces every touch to sit idle for up to 350ms (or 20pts of
  /// travel) before the cursor is allowed to move at all, because both of them
  /// have to wait to see whether it turns out to be a long press. Owning the
  /// touch directly removes that dead zone: the cursor tracks from frame one,
  /// and holding still for a moment promotes the same touch into a held click.
  private var pressStartTime: Date?
  private var pressStartLocation: CGPoint = .zero
  private var lastTouchLocation: CGPoint = .zero

  /// Finger travel that equals one scroll click.
  private static let pointsPerScrollClick: CGFloat = 26
  private static let trackpadSensitivity: CGFloat = 1.4
  private static let maximumZoom: CGFloat = 5
  /// How long a stationary touch is held before it becomes a click-and-drag.
  private static let clickEngageDelay: TimeInterval = 0.35
  /// Movement allowed during that hold before it's treated as a plain drag instead.
  private static let clickEngageMovementTolerance: CGFloat = 20
  /// A touch that lifts within this long, having moved less than the tolerance
  /// below, counts as a click rather than a drag.
  private static let tapMaxDuration: TimeInterval = 0.3
  private static let tapMaxMovement: CGFloat = 10

  private var primaryTouch: UILongPressGestureRecognizer!
  private var twoFingerTap: UITapGestureRecognizer!
  private var twoFingerPan: UIPanGestureRecognizer!
  private var pinch: UIPinchGestureRecognizer!
  private var twoFingerDoubleTap: UITapGestureRecognizer!
  private var panZoomDoubleTap: UITapGestureRecognizer!

  override init(frame: CGRect) {
    super.init(frame: frame)
    setUp()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    setUp()
  }

  private func setUp() {
    clipsToBounds = true

    videoContainer.backgroundColor = .clear
    addSubview(videoContainer)

    videoView.translatesAutoresizingMaskIntoConstraints = false
    videoContainer.addSubview(videoView)
    NSLayoutConstraint.activate([
      videoView.leadingAnchor.constraint(equalTo: videoContainer.leadingAnchor),
      videoView.trailingAnchor.constraint(equalTo: videoContainer.trailingAnchor),
      videoView.topAnchor.constraint(equalTo: videoContainer.topAnchor),
      videoView.bottomAnchor.constraint(equalTo: videoContainer.bottomAnchor)
    ])

    setUpGestures()
    isAccessibilityElement = true
    accessibilityLabel = "Remote screen"
    accessibilityHint = "Tap to click, drag to move the pointer, two-finger drag to scroll."
    accessibilityTraits = .allowsDirectInteraction
  }

  // MARK: - Configuration

  func apply(rotation: ScreenRotation, fitMode: VideoFitMode) {
    guard rotation != self.rotation || fitMode != self.fitMode else { return }
    self.rotation = rotation
    self.fitMode = fitMode
    // A change in framing invalidates any pan the user had applied.
    offset = .zero
    UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0) {
      self.layoutIfNeeded()
      self.applyLayout()
    }
  }

  func attach(track: RTCVideoTrack?) {
    guard track !== attachedTrack else { return }

    if let existing = countingRenderer {
      attachedTrack?.remove(existing)
    }
    attachedTrack = track

    guard let track else {
      countingRenderer = nil
      renderedVideoSize = nil
      return
    }

    videoView.onFirstEnqueue = { [weak self] size in
      self?.input?.log.record(
        .media,
        "First frame handed to the display layer at \(Int(size.width))×\(Int(size.height))"
      )
    }
    videoView.onFailure = { [weak self] message in
      self?.input?.log.record(.problem, message)
    }

    let renderer = FrameCountingRenderer(target: videoView) { [weak self] size in
      DispatchQueue.main.async {
        guard let self else { return }
        self.renderedVideoSize = size
        self.setNeedsLayout()
        self.input?.noteRenderedFrame(count: 1, size: size)

        // If the container had no real size when the first frame arrived, the
        // video view was laid out at zero size and nothing was ever drawn on
        // screen even though decode succeeded — a drawing bug, not a media one.
        self.input?.log.record(
          .media,
          "Video view frame: \(Int(self.videoView.frame.width))×\(Int(self.videoView.frame.height)) inside container \(Int(self.videoContainer.frame.width))×\(Int(self.videoContainer.frame.height)) at (\(Int(self.videoContainer.frame.origin.x)), \(Int(self.videoContainer.frame.origin.y)))"
        )

        if self.bounds.width < 1 || self.bounds.height < 1 {
          self.input?.log.record(
            .problem,
            "First frame arrived while the video container had zero size (\(Int(self.bounds.width))×\(Int(self.bounds.height))). The picture will not appear until a layout pass gives it real bounds."
          )
        } else {
          self.input?.log.record(
            .media,
            "Video container size at first frame: \(Int(self.bounds.width))×\(Int(self.bounds.height))"
          )
        }
      }
    } onCount: { [weak self] count in
      DispatchQueue.main.async {
        guard let self else { return }
        self.input?.noteRenderedFrame(count: count, size: nil)
        // A stall shows up here as the count simply never advancing past 1 or 2
        // in the log, distinct from frames never starting at all.
        self.input?.log.record(.media, "Frames rendered so far: \(count)")
      }
    }
    countingRenderer = renderer
    track.add(renderer)
  }

  /// Resolution the layout uses: the device's report when available, otherwise the
  /// size of the frames actually arriving, and 16:9 until either is known.
  private var effectiveVideoSize: CGSize {
    reportedVideoSize ?? renderedVideoSize ?? CGSize(width: 16, height: 9)
  }

  private var layout: ScreenLayout {
    ScreenLayout(
      containerSize: bounds.size,
      videoSize: effectiveVideoSize,
      rotation: rotation,
      fitMode: fitMode,
      zoom: zoom,
      offset: offset
    )
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    applyLayout()
  }

  private func applyLayout() {
    let layout = self.layout
    let size = layout.videoViewSize
    guard size.width > 0, size.height > 0 else { return }

    videoContainer.transform = .identity
    videoContainer.bounds = CGRect(origin: .zero, size: size)
    videoContainer.center = layout.center
    videoContainer.transform = CGAffineTransform(rotationAngle: rotation.radians)
    // The Metal view follows through its constraints, so it is never asked to
    // reconcile a hand-assigned frame with the layout engine.
    videoContainer.layoutIfNeeded()
  }

  // MARK: - Gestures

  private func setUpGestures() {
    // minimumPressDuration = 0 means this recognizer claims the touch the
    // instant it lands, with nothing else to wait on — see the property
    // comment above for why that matters.
    primaryTouch = UILongPressGestureRecognizer(target: self, action: #selector(handlePrimaryTouch))
    primaryTouch.minimumPressDuration = 0
    primaryTouch.numberOfTouchesRequired = 1
    primaryTouch.delegate = self
    addGestureRecognizer(primaryTouch)

    twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap))
    twoFingerTap.numberOfTapsRequired = 1
    twoFingerTap.numberOfTouchesRequired = 2
    addGestureRecognizer(twoFingerTap)

    twoFingerDoubleTap = UITapGestureRecognizer(target: self, action: #selector(handleResetZoom))
    twoFingerDoubleTap.numberOfTapsRequired = 2
    twoFingerDoubleTap.numberOfTouchesRequired = 2
    addGestureRecognizer(twoFingerDoubleTap)

    panZoomDoubleTap = UITapGestureRecognizer(target: self, action: #selector(handleResetZoom))
    panZoomDoubleTap.numberOfTapsRequired = 2
    panZoomDoubleTap.numberOfTouchesRequired = 1
    panZoomDoubleTap.isEnabled = false
    addGestureRecognizer(panZoomDoubleTap)

    twoFingerPan = UIPanGestureRecognizer(target: self, action: #selector(handleTwoFingerPan))
    twoFingerPan.minimumNumberOfTouches = 2
    twoFingerPan.maximumNumberOfTouches = 2
    addGestureRecognizer(twoFingerPan)

    pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch))
    addGestureRecognizer(pinch)

    twoFingerTap.require(toFail: twoFingerDoubleTap)
    twoFingerPan.require(toFail: twoFingerTap)
  }

  override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    if isGamepadActive && gestureRecognizer == primaryTouch {
      let point = gestureRecognizer.location(in: self)
      let w = bounds.width
      let h = bounds.height
      guard w > 0, h > 0 else { return true }
      let isLandscape = w > h
      if isLandscape {
        if point.x < w * 0.44 || point.x > w * 0.56 || point.y < 90 {
          return false
        }
      } else {
        if point.y > h * 0.45 || point.y < 80 {
          return false
        }
      }
    }
    return true
  }

  private func updateGestureAvailability() {
    // In pan-and-zoom mode the same drags reframe the picture instead of
    // reaching the remote computer.
    primaryTouch.isEnabled = !isPanZoomMode
    twoFingerTap.isEnabled = !isPanZoomMode
    twoFingerPan.isEnabled = !isPanZoomMode
    panZoomDoubleTap.isEnabled = isPanZoomMode
  }

  @objc private func handleResetZoom() {
    onInteraction?()
    resetFraming()
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
  }

  @objc private func handleTwoFingerTap(_ gesture: UITapGestureRecognizer) {
    onInteraction?()
    guard let normalized = layout.normalizedPoint(for: gesture.location(in: self)) else { return }
    cursor = normalized
    click(.right, at: normalized)
  }

  /// Everything a single finger does: move the cursor immediately on touch-down,
  /// promote to a held click if the touch stays roughly put past
  /// `clickEngageDelay`, and treat a quick release as a plain click.
  @objc private func handlePrimaryTouch(_ gesture: UILongPressGestureRecognizer) {
    let point = gesture.location(in: self)

    if isGamepadActive {
      let w = bounds.width
      let h = bounds.height
      if w > 0, h > 0 {
        let isLandscape = w > h
        if isLandscape {
          if point.x < w * 0.44 || point.x > w * 0.56 || point.y < 90 {
            return
          }
        } else {
          if point.y > h * 0.45 || point.y < 80 {
            return
          }
        }
      }
    }

    onInteraction?()

    if isPanZoomMode {
      switch gesture.state {
      case .began:
        offsetAtPanStart = offset
        lastTouchLocation = point
      case .changed:
        let translation = CGSize(width: point.x - lastTouchLocation.x, height: point.y - lastTouchLocation.y)
        offset = layout.clampedOffset(CGSize(
          width: offset.width + translation.width,
          height: offset.height + translation.height
        ))
        lastTouchLocation = point
        applyLayout()
      default:
        break
      }
      return
    }

    switch gesture.state {
    case .began:
      pressStartTime = Date()
      pressStartLocation = point
      lastTouchLocation = point
      heldButtons = []
      if pointerMode == .direct {
        cursor = layout.clampedNormalizedPoint(for: point)
      }
      sendPointer(at: cursor, buttons: [])

    case .changed:
      // A touch that has sat within a small radius long enough is promoted to
      // a held click, the touch equivalent of pressing and holding the button.
      if heldButtons.isEmpty,
         let started = pressStartTime,
         Date().timeIntervalSince(started) >= Self.clickEngageDelay,
         distance(point, pressStartLocation) < Self.clickEngageMovementTolerance {
        heldButtons = .left
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
      }

      switch pointerMode {
      case .direct:
        cursor = layout.clampedNormalizedPoint(for: point)
      case .trackpad:
        let translation = CGSize(width: point.x - lastTouchLocation.x, height: point.y - lastTouchLocation.y)
        let local = layout.unrotatedDelta(translation)
        let size = layout.videoViewSize
        if size.width > 0, size.height > 0 {
          cursor = CGPoint(
            x: min(max(cursor.x + local.width * Self.trackpadSensitivity / size.width, 0), 1),
            y: min(max(cursor.y + local.height * Self.trackpadSensitivity / size.height, 0), 1)
          )
        }
      }
      lastTouchLocation = point
      sendPointer(at: cursor, buttons: heldButtons)

    case .ended, .cancelled, .failed:
      if !heldButtons.isEmpty {
        heldButtons = []
        sendPointer(at: cursor, buttons: [])
      } else if let started = pressStartTime,
                Date().timeIntervalSince(started) < Self.tapMaxDuration,
                distance(point, pressStartLocation) < Self.tapMaxMovement {
        // A quick, mostly-stationary touch is a click at wherever the cursor
        // currently is — the touch location in direct mode, or the trackpad's
        // last position in trackpad mode.
        click(.left, at: cursor)
      }
      pressStartTime = nil

    default:
      break
    }
  }

  private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    hypot(a.x - b.x, a.y - b.y)
  }

  @objc private func handleTwoFingerPan(_ gesture: UIPanGestureRecognizer) {
    onInteraction?()
    switch gesture.state {
    case .began:
      scrollAccumulator = 0
      gesture.setTranslation(.zero, in: self)
    case .changed:
      let translation = gesture.translation(in: self)
      gesture.setTranslation(.zero, in: self)
      // Rotate the gesture into the remote screen's axes so scrolling still follows
      // the content when the view is turned sideways.
      scrollAccumulator += layout.unrotatedDelta(CGSize(width: translation.x, height: translation.y)).height

      let clicks = Int((scrollAccumulator / Self.pointsPerScrollClick).rounded(.towardZero))
      guard clicks != 0 else { return }
      scrollAccumulator -= CGFloat(clicks) * Self.pointsPerScrollClick
      // Dragging the content up scrolls down, matching every other touch surface.
      input?.sendWheel(clicks)
    default:
      break
    }
  }

  @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
    onInteraction?()
    switch gesture.state {
    case .began:
      zoomAtPinchStart = zoom
    case .changed:
      zoom = min(max(zoomAtPinchStart * gesture.scale, 1), Self.maximumZoom)
      offset = layout.clampedOffset(offset)
      applyLayout()
    case .ended, .cancelled:
      if zoom <= 1.02 {
        zoom = 1
        offset = .zero
        UIView.animate(withDuration: 0.25) { self.applyLayout() }
      }
    default:
      break
    }
  }

  /// Returns the picture to its default framing.
  func resetFraming() {
    zoom = 1
    offset = .zero
    UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0) {
      self.applyLayout()
    }
  }

  // MARK: - Sending input

  private func sendPointer(at normalized: CGPoint, buttons: HIDService.MouseButton) {
    let coordinates = ScreenLayout.absoluteCoordinates(for: normalized)
    input?.sendPointer(x: coordinates.x, y: coordinates.y, buttons: buttons)
  }

  private func click(_ button: HIDService.MouseButton, at normalized: CGPoint) {
    sendPointer(at: normalized, buttons: button)
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
      self?.sendPointer(at: normalized, buttons: [])
    }
  }
}
