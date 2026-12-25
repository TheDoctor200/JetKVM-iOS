import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import WebRTC

/// The remote screen, rendered full-bleed with rotation, zoom, and touch input.
struct KVMVideoView: UIViewRepresentable {
  let session: KVMSession
  let preferences: ViewerPreferences
  let controller: KVMScreenController
  @Binding var isPanZoomMode: Bool
  var isGamepadActive: Bool = false
  var tint: Color = .accentColor
  var onInteraction: () -> Void
  var onToggleControls: () -> Void = {}
  var onKeyboardVisibilityChange: (Bool) -> Void = { _ in }
  var onOpenKeyPanel: () -> Void = {}
  /// Rotation the floating controls are drawn with, so touch zones and the
  /// cursor band are judged the way the person is holding the phone.
  var controlRotation: ScreenRotation = .none
  var onCursorBandChange: (CursorBand) -> Void = { _ in }

  func makeUIView(context: Context) -> KVMScreenView {
    let view = KVMScreenView()
    view.backgroundColor = .black
    controller.view = view
    configure(view)
    return view
  }

  func updateUIView(_ uiView: KVMScreenView, context: Context) {
    controller.view = uiView
    configure(uiView)
    uiView.attach(track: session.manager.videoTrack)

    let state = session.manager.videoState
    if state.width > 0, state.height > 0 {
      uiView.reportedVideoSize = CGSize(width: state.width, height: state.height)
    }
  }

  private func configure(_ view: KVMScreenView) {
    view.onInteraction = onInteraction
    view.onToggleControls = onToggleControls
    view.onKeyboardVisibilityChange = onKeyboardVisibilityChange
    view.onOpenKeyPanel = onOpenKeyPanel
    view.session = session
    view.input = session.manager
    view.isPanZoomMode = isPanZoomMode
    view.isObserveOnly = preferences.isObserveOnly
    view.isGamepadActive = isGamepadActive
    view.pointerMode = preferences.pointerMode
    view.pointerSpeed = CGFloat(preferences.pointerSpeed)
    view.showsTouchFeedback = preferences.showsTouchFeedback
    view.predictsTouches = preferences.predictsTouches
    view.instantTrackpadClicks = preferences.instantTrackpadClicks
    view.onCursorBandChange = onCursorBandChange
    view.controlRotation = controlRotation
    view.tintColor = UIColor(tint)
    view.apply(rotation: preferences.rotation, fitMode: preferences.fitMode)
    view.followsCursor = preferences.followsCursor
    view.prefersHighFrameRate = session.performance.isBoosting
  }

  static func dismantleUIView(_ uiView: KVMScreenView, coordinator: ()) {
    uiView.tearDown()
    uiView.attach(track: nil)
  }
}

/// Hosts the video renderer and translates touches, pointer devices, and
/// keyboards into HID reports.
///
/// The renderer is laid out at the remote screen's own aspect ratio and then turned
/// with a transform, so `ScreenLayout` can map any touch straight back through the
/// same rotation.
///
/// Gestures:
/// - Tap: click. Touch and hold, then release: right-click. Hold, then drag: drag
///   with the button held.
/// - Two-finger tap: right-click. Two-finger drag: scroll (or pan a zoomed picture
///   to its edge, then scroll). Pinch: zoom around the fingers.
/// - Two-finger double-tap: show or hide the toolbar.
/// - Three-finger tap: middle-click. Three-finger swipe: switch desktops, or open
///   the overview.
final class KVMScreenView: UIView, UIGestureRecognizerDelegate, UIPointerInteractionDelegate {
  var onInteraction: (() -> Void)?
  var onToggleControls: (() -> Void)?
  var onKeyboardVisibilityChange: ((Bool) -> Void)?
  var onOpenKeyPanel: (() -> Void)? {
    didSet { softKeyboard.model.onOpenKeyPanel = { [weak self] in self?.onOpenKeyPanel?() } }
  }

  weak var session: KVMSession? {
    didSet {
      guard session !== oldValue else { return }
      softKeyboard.model.session = session
      videoView.snapshotStore = session?.snapshots
    }
  }
  weak var input: WebRTCManager? {
    didSet { keyForwarder.input = input }
  }
  var isGamepadActive = false

  var isPanZoomMode = false {
    didSet { guard isPanZoomMode != oldValue else { return }; updateGestureAvailability() }
  }
  var isObserveOnly = false {
    didSet {
      guard isObserveOnly != oldValue else { return }
      updateGestureAvailability()
      if isObserveOnly { setSoftKeyboardVisible(false) }
    }
  }
  var pointerMode: PointerMode = .direct
  var pointerSpeed: CGFloat = 1
  var showsTouchFeedback = true
  /// Send the pointer about a frame ahead of the finger, from iOS's prediction.
  var predictsTouches = true
  /// Trackpad taps click at once; dragging is touch and hold, then drag.
  var instantTrackpadClicks = false {
    didSet {
      guard instantTrackpadClicks != oldValue else { return }
      flushPendingTapClick()
      tapDrag.clear()
    }
  }
  var onCursorBandChange: ((CursorBand) -> Void)?
  var controlRotation: ScreenRotation = .none {
    didSet { if controlRotation != oldValue { updateCursorBand() } }
  }

  /// Ultra Performance: hold the display at its top refresh rate, so touches
  /// are sampled and frames presented as often as the hardware allows, and show
  /// the newest frame rather than queued ones.
  var prefersHighFrameRate = false {
    didSet {
      guard prefersHighFrameRate != oldValue else { return }
      videoView.prefersLowestLatency = prefersHighFrameRate
      if prefersHighFrameRate { startHighFrameRate() } else { stopHighFrameRate() }
    }
  }
  private var highFrameRateLink: CADisplayLink?

  /// Keep the cursor in view: a picture bigger than the screen pans itself as
  /// the cursor nears an edge, and a finger held at an edge scrolls the picture.
  var followsCursor = false {
    didSet {
      guard followsCursor != oldValue else { return }
      if followsCursor { engageFollowCursor() } else { stopEdgePan() }
    }
  }

  /// Resolution reported by the device, which is authoritative for aspect ratio.
  var reportedVideoSize: CGSize? {
    didSet { guard reportedVideoSize != oldValue else { return }; setNeedsLayout() }
  }

  /// Plain view that carries the size, position, and rotation.
  ///
  /// The video view is pinned to this wrapper with constraints and the wrapper is
  /// what gets transformed, so the renderer never has to reconcile a hand-assigned
  /// frame with the layout engine SwiftUI hosts it in.
  private let videoContainer = UIView(frame: .zero)
  private let videoView = SampleBufferVideoView(frame: .zero)
  private let feedbackView = TouchFeedbackView(frame: .zero)
  private let softKeyboard = SoftKeyboardInputView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
  private let keyForwarder = HardwareKeyForwarder()
  private var attachedTrack: RTCVideoTrack?
  private var renderedVideoSize: CGSize?
  /// Counts frames on their way into the renderer so a drawing problem can be
  /// told apart from a media problem.
  private var countingRenderer: FrameCountingRenderer?

  private var rotation: ScreenRotation = .none
  private var fitMode: VideoFitMode = .fit
  private var zoom: CGFloat = 1
  private var offset: CGSize = .zero
  /// Height of the live keyboard where it overlaps this view, so the picture can
  /// shrink to stay visible above it.
  private var keyboardInset: CGFloat = 0

  /// Normalized cursor position, kept so trackpad mode has somewhere to move from.
  private var cursor = CGPoint(x: 0.5, y: 0.5)
  private var heldButtons: HIDService.MouseButton = []
  private var scrollAccumulator: CGFloat = 0
  private var pointerScrollAccumulator: CGFloat = 0
  private var zoomAtPinchStart: CGFloat = 1
  private var offsetAtPinchStart: CGSize = .zero

  // Single-finger touch state, tracked by hand rather than composed from competing
  // recognizers so the cursor follows from the first frame of a touch with no
  // dead zone while a long press is being decided.
  private var pressStartTime: Date?
  private var pressStartLocation: CGPoint = .zero
  private var lastTouchLocation: CGPoint = .zero
  /// The touch has been held still long enough to become a right-click (on
  /// release) or a drag (on movement).
  private var isHoldArmed = false
  private var holdTimer: Timer?
  /// The current press comes from a mouse or trackpad button, not a finger.
  private var isPointerPress = false
  private var lastTouchType: UITouch.TouchType = .direct

  // Trackpad mode's feel: Mac-style acceleration, tap-then-drag, and scrolling
  // that keeps gliding after the fingers lift.
  private var acceleration = PointerAcceleration()
  private var lastMoveTime: CFTimeInterval = 0
  private var tapDrag = TapDragDetector()
  /// This touch landed just after a tap: moving drags with the button held,
  /// lifting clicks again for a double-click.
  private var isTapDragTouch = false
  /// A tap's click, held back for a moment in case the next touch drags.
  private var pendingTapClick: DispatchWorkItem?
  private var pendingTapCursor: CGPoint?
  /// The trackpad gain of the latest movement, for placing the predicted pointer.
  private var lastTrackpadGain: CGFloat = 1
  /// Holds the display at its top refresh rate while a finger is down, so iOS
  /// delivers touches as often as it samples them.
  private var touchBoostLink: CADisplayLink?
  private var touchBoostEnd: DispatchWorkItem?
  private var momentum = ScrollMomentum()
  private var momentumLink: CADisplayLink?
  private var lastMomentumTick: CFTimeInterval = 0
  /// The latest two-finger movement scrolled the remote screen rather than
  /// panning a zoomed picture, so lifting can glide.
  private var twoFingerPanScrolled = false

  private var cursorBand: CursorBand = .middle
  private var edgePanLink: CADisplayLink?
  /// Where the finger is while edge panning, so the cursor can follow the
  /// content sliding under it.
  private var edgePanPoint: CGPoint?
  /// Distance from an edge at which a held finger starts panning the picture.
  private static let edgePanZone: CGFloat = 56
  /// Fastest edge pan, in points per frame, reached with the finger at the edge.
  private static let edgePanMaxSpeed: CGFloat = 14
  /// Height of the strip along the top and bottom of the controls where the
  /// cursor pushes the control bar to the other edge.
  private static let cursorBandHeight: CGFloat = 110

  /// Finger travel that equals one scroll click, before the speed preference.
  private static let pointsPerScrollClick: CGFloat = 26
  /// Trackpad movement at the curve's 1× point, before acceleration and the
  /// speed preference.
  private static let trackpadBaseScale: CGFloat = 1.2
  private static let maximumZoom: CGFloat = 6
  /// How long a stationary touch is held before it arms a right-click or drag.
  private static let holdEngageDelay: TimeInterval = 0.45
  /// Movement allowed during that hold before it's treated as a plain move instead.
  private static let holdMovementTolerance: CGFloat = 14
  /// Movement after the hold engages that turns it into a drag.
  private static let armedDragThreshold: CGFloat = 6
  /// A touch that lifts having moved less than this, before the hold engages,
  /// counts as a click rather than a drag.
  private static let tapMaxMovement: CGFloat = 10

  private var primaryTouch: PredictiveTouchRecognizer!
  private var twoFingerTap: UITapGestureRecognizer!
  private var twoFingerPan: UIPanGestureRecognizer!
  private var pinch: UIPinchGestureRecognizer!
  private var twoFingerDoubleTap: UITapGestureRecognizer!
  private var panZoomDoubleTap: UITapGestureRecognizer!
  private var threeFingerTap: UITapGestureRecognizer!
  private var threeFingerSwipes: [UISwipeGestureRecognizer] = []
  private var hover: UIHoverGestureRecognizer!
  private var secondaryClick: UITapGestureRecognizer!
  private var pointerScroll: UIPanGestureRecognizer!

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

    feedbackView.frame = bounds
    feedbackView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(feedbackView)

    softKeyboard.alpha = 0.01
    softKeyboard.forwarder = keyForwarder
    softKeyboard.model.onDismiss = { [weak self] in self?.setSoftKeyboardVisible(false) }
    softKeyboard.onFocusChange = { [weak self] focused in
      guard let self else { return }
      self.onKeyboardVisibilityChange?(focused)
      if !focused { self.updateKeyboardInset(0, duration: 0.25) }
    }
    addSubview(softKeyboard)

    setUpGestures()
    addInteraction(UIPointerInteraction(delegate: self))

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(keyboardWillChangeFrame(_:)),
      name: UIResponder.keyboardWillChangeFrameNotification,
      object: nil
    )

    isAccessibilityElement = true
    accessibilityLabel = "Remote screen"
    accessibilityHint = "Tap to click, touch and hold to right-click, drag with two fingers to scroll."
    accessibilityTraits = .allowsDirectInteraction
  }

  func tearDown() {
    stopTouchBoost()
    stopMomentum()
    pendingTapClick?.cancel()
    pendingTapClick = nil
    stopEdgePan()
    stopHighFrameRate()
    holdTimer?.invalidate()
    keyForwarder.releaseAll()
    if softKeyboard.isFirstResponder { softKeyboard.resignFirstResponder() }
    NotificationCenter.default.removeObserver(self)
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    guard window != nil else { return }
    // Take keyboard focus so a connected hardware keyboard types on the host
    // without any extra step.
    DispatchQueue.main.async { [weak self] in
      guard let self, self.window != nil, !self.softKeyboard.isFirstResponder else { return }
      self.becomeFirstResponder()
    }
  }

  // MARK: - Configuration

  func apply(rotation: ScreenRotation, fitMode: VideoFitMode) {
    guard rotation != self.rotation || fitMode != self.fitMode else { return }
    self.rotation = rotation
    self.fitMode = fitMode
    // A change in framing invalidates any pan the user had applied.
    offset = .zero
    zoom = 1
    animateLayout()
    if followsCursor { engageFollowCursor() }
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
        // The first few ticks show frames starting to flow; after that a
        // checkpoint every ~30 seconds is enough to spot a stall without
        // crowding everything else out of the log.
        if count <= 90 || count % 1800 == 0 {
          self.input?.log.record(.media, "Frames rendered so far: \(count)")
        }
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
      containerSize: CGSize(width: bounds.width, height: max(bounds.height - keyboardInset, 1)),
      videoSize: effectiveVideoSize,
      rotation: rotation,
      fitMode: fitMode,
      zoom: zoom,
      offset: offset,
      pixelsPerPoint: traitCollection.displayScale
    )
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    offset = layout.clampedOffset(offset)
    applyLayout()
    if pendingFollowZoom { engageFollowCursor() }
  }

  private func applyLayout() {
    let layout = self.layout
    let size = layout.videoViewSize
    guard size.width > 0, size.height > 0 else { return }

    videoContainer.transform = .identity
    videoContainer.bounds = CGRect(origin: .zero, size: size)
    videoContainer.center = layout.center
    videoContainer.transform = CGAffineTransform(rotationAngle: rotation.radians)
    // The renderer follows through its constraints, so it is never asked to
    // reconcile a hand-assigned frame with the layout engine.
    videoContainer.layoutIfNeeded()
  }

  private func animateLayout() {
    UIView.animate(
      withDuration: 0.42,
      delay: 0,
      usingSpringWithDamping: 0.86,
      initialSpringVelocity: 0,
      options: [.allowUserInteraction, .beginFromCurrentState]
    ) {
      self.applyLayout()
    }
  }

  // MARK: - Zoom

  /// Zooms one step around the middle of the view.
  func zoom(by factor: CGFloat) {
    let startZoom = zoom
    let startOffset = offset
    zoom = min(max(zoom * factor, 1), Self.maximumZoom)
    let current = layout
    let middle = CGPoint(x: current.containerSize.width / 2, y: current.containerSize.height / 2)
    offset = zoom <= 1 ? .zero : current.anchoredOffset(anchor: middle, startZoom: startZoom, startOffset: startOffset)
    animateLayout()
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
  }

  /// Returns the picture to its default framing.
  func resetFraming() {
    zoom = 1
    offset = .zero
    animateLayout()
  }

  // MARK: - Refresh rate

  /// A display link that asks for the top of ProMotion's range keeps the whole
  /// screen at 120 Hz while it runs, which also raises the touch sampling rate.
  private func startHighFrameRate() {
    guard highFrameRateLink == nil else { return }
    let link = CADisplayLink(target: self, selector: #selector(highFrameRateTick))
    let maximum = Float(window?.screen.maximumFramesPerSecond ?? 120)
    link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, maximum), maximum: maximum, preferred: maximum)
    link.add(to: .main, forMode: .common)
    highFrameRateLink = link
  }

  private func stopHighFrameRate() {
    highFrameRateLink?.invalidate()
    highFrameRateLink = nil
  }

  @objc private func highFrameRateTick() {}

  // MARK: - Follow cursor

  private var pendingFollowZoom = false
  /// Zoom used when Follow Cursor turns on with the whole picture in view, so
  /// there's something to follow.
  private static let followZoom: CGFloat = 2

  /// Zooms in around the cursor if the picture fits entirely, since following
  /// only means something when part of the screen is out of view.
  private func engageFollowCursor() {
    guard bounds.width > 0, bounds.height > 0 else {
      pendingFollowZoom = true
      return
    }
    pendingFollowZoom = false
    if !layout.canPan {
      zoom = min(max(Self.followZoom, zoom), Self.maximumZoom)
    }
    centerOnCursor()
  }

  private func centerOnCursor() {
    let current = layout
    let point = current.viewPoint(forNormalized: cursor)
    let middle = CGPoint(x: current.containerSize.width / 2, y: current.containerSize.height / 2)
    offset = current.clampedOffset(CGSize(
      width: offset.width + middle.x - point.x,
      height: offset.height + middle.y - point.y
    ))
    animateLayout()
  }

  /// Pans just enough to bring the cursor back inside a comfortable margin.
  private func keepCursorVisible(animated: Bool) {
    guard followsCursor else { return }
    let current = layout
    guard current.canPan else { return }
    let point = current.viewPoint(forNormalized: cursor)
    let size = current.containerSize
    let marginX = max(60, size.width * 0.18)
    let marginY = max(60, size.height * 0.18)

    var shift = CGSize.zero
    if point.x < marginX {
      shift.width = marginX - point.x
    } else if point.x > size.width - marginX {
      shift.width = size.width - marginX - point.x
    }
    if point.y < marginY {
      shift.height = marginY - point.y
    } else if point.y > size.height - marginY {
      shift.height = size.height - marginY - point.y
    }
    guard shift != .zero else { return }

    let newOffset = current.clampedOffset(CGSize(width: offset.width + shift.width, height: offset.height + shift.height))
    guard newOffset != offset else { return }
    offset = newOffset
    if animated { animateLayout() } else { applyLayout() }
  }

  /// In direct mode the cursor is under the finger, so following means panning
  /// while the finger rests near an edge — faster the closer it gets.
  private func updateEdgePan(for point: CGPoint) {
    guard followsCursor, pointerMode == .direct, layout.canPan else {
      stopEdgePan()
      return
    }
    edgePanPoint = point
    guard edgePanLink == nil else { return }
    let link = CADisplayLink(target: self, selector: #selector(stepEdgePan))
    link.add(to: .main, forMode: .common)
    edgePanLink = link
  }

  private func stopEdgePan() {
    edgePanLink?.invalidate()
    edgePanLink = nil
    edgePanPoint = nil
  }

  @objc private func stepEdgePan() {
    guard let point = edgePanPoint else {
      stopEdgePan()
      return
    }
    let size = layout.containerSize
    func speed(atDistance distance: CGFloat) -> CGFloat {
      guard distance < Self.edgePanZone else { return 0 }
      return (1 - max(distance, 0) / Self.edgePanZone) * Self.edgePanMaxSpeed
    }
    // A finger near the left edge reveals more of the left, which moves the
    // picture to the right, and so on for each edge.
    let dx = speed(atDistance: point.x) - speed(atDistance: size.width - point.x)
    let dy = speed(atDistance: point.y) - speed(atDistance: size.height - point.y)
    guard dx != 0 || dy != 0 else { return }

    let newOffset = layout.clampedOffset(CGSize(width: offset.width + dx, height: offset.height + dy))
    guard newOffset != offset else { return }
    offset = newOffset
    applyLayout()
    // The content slid under a still finger, so the cursor moves with it.
    cursor = layout.clampedNormalizedPoint(for: point)
    sendPointer(at: cursor, buttons: heldButtons)
  }

  private func updateCursorBand() {
    guard bounds.width > 0, bounds.height > 0 else { return }
    let space = ControlSpace(screenSize: bounds.size, rotation: controlRotation)
    let band = space.band(for: layout.viewPoint(forNormalized: cursor), bandHeight: Self.cursorBandHeight)
    guard band != cursorBand else { return }
    cursorBand = band
    onCursorBandChange?(band)
  }

  // MARK: - Keyboards

  override var canBecomeFirstResponder: Bool { true }

  @discardableResult
  override func resignFirstResponder() -> Bool {
    let resigned = super.resignFirstResponder()
    if resigned { keyForwarder.releaseAll() }
    return resigned
  }

  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if keyForwarder.handle(presses, isDown: true) != true {
      super.pressesBegan(presses, with: event)
    }
  }

  override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if keyForwarder.handle(presses, isDown: false) != true {
      super.pressesEnded(presses, with: event)
    }
  }

  override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if keyForwarder.handle(presses, isDown: false) != true {
      super.pressesCancelled(presses, with: event)
    }
  }

  func setSoftKeyboardVisible(_ visible: Bool) {
    if visible {
      guard !isObserveOnly else { return }
      softKeyboard.becomeFirstResponder()
    } else if softKeyboard.isFirstResponder {
      softKeyboard.resignFirstResponder()
      becomeFirstResponder()
    }
  }

  @objc private func keyboardWillChangeFrame(_ notification: Notification) {
    guard softKeyboard.isFirstResponder,
          let window,
          let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
    let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
    let keyboardInView = convert(window.screen.coordinateSpace.convert(frame, to: window), from: window)
    updateKeyboardInset(max(0, bounds.maxY - keyboardInView.minY), duration: duration)
  }

  private func updateKeyboardInset(_ inset: CGFloat, duration: Double) {
    guard abs(inset - keyboardInset) > 0.5 else { return }
    keyboardInset = inset
    offset = layout.clampedOffset(offset)
    UIView.animate(withDuration: duration, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
      self.applyLayout()
    }
  }

  // MARK: - Pointer devices

  func pointerInteraction(
    _ interaction: UIPointerInteraction,
    styleFor region: UIPointerRegion
  ) -> UIPointerStyle? {
    // The host draws its own cursor in the video, so a second one from iPadOS
    // would only get in the way.
    isObserveOnly || isPanZoomMode ? nil : .hidden()
  }

  // MARK: - Gestures

  private func setUpGestures() {
    // minimumPressDuration = 0 means this recognizer claims the touch the
    // instant it lands, with nothing else to wait on — see the property
    // comments above for why that matters.
    primaryTouch = PredictiveTouchRecognizer(target: self, action: #selector(handlePrimaryTouch))
    primaryTouch.minimumPressDuration = 0
    primaryTouch.numberOfTouchesRequired = 1
    primaryTouch.delegate = self
    addGestureRecognizer(primaryTouch)

    twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap))
    twoFingerTap.numberOfTapsRequired = 1
    twoFingerTap.numberOfTouchesRequired = 2
    addGestureRecognizer(twoFingerTap)

    twoFingerDoubleTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerDoubleTap))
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
    twoFingerPan.allowedScrollTypesMask = []
    twoFingerPan.delegate = self
    addGestureRecognizer(twoFingerPan)

    pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch))
    pinch.delegate = self
    addGestureRecognizer(pinch)

    threeFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleThreeFingerTap))
    threeFingerTap.numberOfTouchesRequired = 3
    addGestureRecognizer(threeFingerTap)

    for direction in [UISwipeGestureRecognizer.Direction.left, .right, .up, .down] {
      let swipe = UISwipeGestureRecognizer(target: self, action: #selector(handleThreeFingerSwipe))
      swipe.direction = direction
      swipe.numberOfTouchesRequired = 3
      addGestureRecognizer(swipe)
      threeFingerSwipes.append(swipe)
    }

    // A mouse or trackpad on iPad: hovering moves the cursor, the secondary
    // button right-clicks, and its scroll wheel or two-finger swipe scrolls.
    hover = UIHoverGestureRecognizer(target: self, action: #selector(handleHover))
    addGestureRecognizer(hover)

    secondaryClick = UITapGestureRecognizer(target: self, action: #selector(handleSecondaryClick))
    secondaryClick.buttonMaskRequired = .secondary
    secondaryClick.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
    addGestureRecognizer(secondaryClick)

    pointerScroll = UIPanGestureRecognizer(target: self, action: #selector(handlePointerScroll))
    pointerScroll.allowedScrollTypesMask = .all
    pointerScroll.allowedTouchTypes = []
    addGestureRecognizer(pointerScroll)

    twoFingerTap.require(toFail: twoFingerDoubleTap)
    threeFingerSwipes.forEach { threeFingerTap.require(toFail: $0) }
  }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    if gestureRecognizer == primaryTouch {
      lastTouchType = touch.type
    }
    return true
  }

  override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    if gestureRecognizer == pinch {
      // Three fingers are for swipes and the middle click, not zoom.
      return gestureRecognizer.numberOfTouches <= 2
    }
    if gestureRecognizer == primaryTouch {
      let point = gestureRecognizer.location(in: self)
      if isGamepadActive && isInGamepadZone(point) {
        logTouch("Touch at \(describe(point)) ignored: it's on the gamepad.")
        return false
      }
      // A touch on the black bars around the picture isn't aimed at anything
      // on the remote screen. In direct mode (and with a mouse) it would land as
      // a click on the picture's nearest edge — often the taskbar — so ignore it.
      // Trackpad mode moves the cursor relatively, so it can start anywhere.
      let aimsAtTouchPoint = pointerMode == .direct || lastTouchType == .indirectPointer
      if aimsAtTouchPoint && !reframesOnly && layout.normalizedPoint(for: point) == nil {
        logTouch("Touch at \(describe(point)) ignored: it's outside the picture (\(describe(layout))).")
        return false
      }
      logTouch(
        "Touch at \(describe(point)) accepted: \(pointerMode.label) mode"
          + (isObserveOnly ? ", observe only (no input sent)" : "")
          + (isPanZoomMode ? ", pan & zoom only (no input sent)" : "")
          + (input?.isHIDReady == true ? "" : ", keyboard and mouse channel not ready")
      )
    }
    return true
  }

  /// How many touches have been written to the connection log. Only the first
  /// few are, enough to explain a dead pointer without filling the log.
  private var loggedTouchCount = 0

  private func logTouch(_ message: String) {
    guard loggedTouchCount < 4 else { return }
    loggedTouchCount += 1
    input?.log.record(.input, message)
  }

  private func describe(_ point: CGPoint) -> String {
    "(\(Int(point.x)), \(Int(point.y)))"
  }

  private func describe(_ layout: ScreenLayout) -> String {
    let size = layout.displaySize
    return "picture \(Int(size.width))×\(Int(size.height)) at \(describe(layout.center)) in \(Int(layout.containerSize.width))×\(Int(layout.containerSize.height))"
  }

  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
  ) -> Bool {
    // Pinching and two-finger dragging happen together naturally; the drag
    // handler stands aside while a pinch is in progress.
    let pair: Set<UIGestureRecognizer> = [pinch, twoFingerPan]
    return pair.contains(gestureRecognizer) && pair.contains(otherGestureRecognizer)
  }

  /// Areas covered by the on-screen gamepad, where touches belong to its controls.
  private func isInGamepadZone(_ screenPoint: CGPoint) -> Bool {
    // The gamepad turns with the other controls, so judge the touch in the
    // same turned space it's drawn in.
    let space = ControlSpace(screenSize: bounds.size, rotation: controlRotation)
    let point = space.controlPoint(for: screenPoint)
    let width = space.size.width
    let height = space.size.height
    guard width > 0, height > 0 else { return false }
    if width > height {
      return point.x < width * 0.44 || point.x > width * 0.56 || point.y < 90
    }
    return point.y > height * 0.45 || point.y < 80
  }

  private func updateGestureAvailability() {
    // In pan-and-zoom mode (and when only observing) the same drags reframe the
    // picture instead of reaching the remote computer.
    let reframesOnly = isPanZoomMode || isObserveOnly
    twoFingerTap.isEnabled = !reframesOnly
    threeFingerTap.isEnabled = !reframesOnly
    threeFingerSwipes.forEach { $0.isEnabled = !reframesOnly }
    hover.isEnabled = !isObserveOnly
    secondaryClick.isEnabled = !isObserveOnly
    pointerScroll.isEnabled = !isObserveOnly
    panZoomDoubleTap.isEnabled = reframesOnly
    keyForwarder.isEnabled = !isObserveOnly
    if reframesOnly { cancelPress() }
  }

  private var reframesOnly: Bool { isPanZoomMode || isObserveOnly }

  @objc private func handleResetZoom() {
    onInteraction?()
    resetFraming()
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
  }

  @objc private func handleTwoFingerDoubleTap() {
    onToggleControls?()
    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
  }

  @objc private func handleTwoFingerTap(_ gesture: UITapGestureRecognizer) {
    onInteraction?()
    // A tap just before keeps its order: its click goes first.
    flushPendingTapClick()
    let location = gesture.location(in: self)
    if pointerMode == .direct {
      guard let normalized = layout.normalizedPoint(for: location) else { return }
      cursor = normalized
    }
    click(.right, at: cursor)
    showRipple(.secondary, at: pointerMode == .direct ? location : layout.viewPoint(forNormalized: cursor))
  }

  @objc private func handleThreeFingerTap(_ gesture: UITapGestureRecognizer) {
    onInteraction?()
    flushPendingTapClick()
    let location = gesture.location(in: self)
    if pointerMode == .direct, let normalized = layout.normalizedPoint(for: location) {
      cursor = normalized
    }
    click(.middle, at: cursor)
    showRipple(.middle, at: pointerMode == .direct ? location : layout.viewPoint(forNormalized: cursor))
    session?.toasts.show("Middle-click", systemImage: "computermouse", duration: .seconds(1))
  }

  @objc private func handleThreeFingerSwipe(_ gesture: UISwipeGestureRecognizer) {
    onInteraction?()
    let action: TouchGestureShortcut
    switch gesture.direction {
    case .left: action = .nextDesktop
    case .right: action = .previousDesktop
    case .up: action = .overview
    default: action = .showDesktop
    }
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    session?.perform(action)
  }

  /// Everything a single finger does: move the cursor immediately on touch-down,
  /// arm a right-click or drag if the touch stays put past `holdEngageDelay`, and
  /// treat a quick release as a plain click.
  @objc private func handlePrimaryTouch(_ gesture: UILongPressGestureRecognizer) {
    let point = gesture.location(in: self)
    onInteraction?()

    if gesture.state == .began, !softKeyboard.isFirstResponder, !isFirstResponder {
      becomeFirstResponder()
    }

    if reframesOnly {
      handlePanTouch(gesture, at: point)
      return
    }

    switch gesture.state {
    case .began:
      stopMomentum()
      startTouchBoost()
      pressStartTime = Date()
      pressStartLocation = point
      lastTouchLocation = point
      heldButtons = []
      isHoldArmed = false
      isTapDragTouch = false
      isPointerPress = lastTouchType == .indirectPointer

      if isPointerPress || pointerMode == .direct {
        cursor = layout.clampedNormalizedPoint(for: point)
      }

      if isPointerPress {
        flushPendingTapClick()
        // A physical button press: down now, up on release, like a real mouse.
        heldButtons = .left
        sendPointer(at: cursor, buttons: heldButtons)
        return
      }

      if pointerMode == .trackpad {
        acceleration.reset()
        lastMoveTime = CACurrentMediaTime()
        isTapDragTouch = !instantTrackpadClicks && tapDrag.touchBegan(at: point, time: CACurrentMediaTime())
        if isTapDragTouch {
          // Keep the held-back click: this touch decides whether it becomes
          // a drag or the first half of a double-click.
          pendingTapClick?.cancel()
          pendingTapClick = nil
        } else {
          flushPendingTapClick()
        }
        showPointerDot()
      }

      sendPointer(at: cursor, buttons: [])
      if !isTapDragTouch {
        startHoldTimer(at: point)
      }

    case .changed:
      if isPointerPress {
        cursor = layout.clampedNormalizedPoint(for: point)
        sendPointer(at: cursor, buttons: heldButtons)
        return
      }

      let travelled = distance(point, pressStartLocation)
      if isTapDragTouch, heldButtons.isEmpty, travelled > Self.armedDragThreshold {
        // Tap, then touch and drag: press where the tap was and drag from there,
        // as with a Mac trackpad's tap-to-click dragging.
        pendingTapCursor = nil
        heldButtons = .left
        sendPointer(at: cursor, buttons: heldButtons)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
      } else if isHoldArmed, heldButtons.isEmpty, travelled > Self.armedDragThreshold {
        if pointerMode == .trackpad && !instantTrackpadClicks {
          // A finger that rested and then moves just moves the pointer, as on
          // a real trackpad. Dragging is tap, then touch and drag.
          isHoldArmed = false
          feedbackView.endHold()
        } else {
          // Held, then moved: press the button where the hold engaged and drag.
          heldButtons = .left
          sendPointer(at: cursor, buttons: heldButtons)
          UIImpactFeedbackGenerator(style: .light).impactOccurred()
          session?.toasts.show("Dragging", detail: "Lift to release the button", systemImage: "hand.draw", duration: .seconds(1.4))
        }
      } else if !isHoldArmed, travelled > Self.holdMovementTolerance {
        cancelHoldTimer()
      }

      moveCursor(to: point)
      let leading = leadingCursor(from: point)
      if pointerMode == .trackpad {
        keepCursorVisible(animated: false)
        showPointerDot(at: leading)
      } else if travelled >= Self.tapMaxMovement || !heldButtons.isEmpty {
        // Only a real drag pans at the edge. A tap near the taskbar wobbles a
        // little, and panning then would slide the target out from under it.
        updateEdgePan(for: point)
      }
      if heldButtons.isEmpty == false {
        feedbackView.moveHold(to: pointerMode == .direct ? point : layout.viewPoint(forNormalized: cursor))
      }
      lastTouchLocation = point
      // The cursor itself stays where the finger really is; only what's sent
      // runs ahead, and the next real sample (or the release) corrects it.
      sendPointer(at: leading, buttons: heldButtons)

    case .ended:
      endTouchBoostSoon()
      cancelHoldTimer()
      stopEdgePan()
      defer {
        resetPressState()
        if pointerMode == .trackpad { feedbackView.hidePointer() }
      }

      if isPointerPress || !heldButtons.isEmpty {
        heldButtons = []
        sendPointer(at: cursor, buttons: [])
        feedbackView.endHold()
        showPointerDot()
        return
      }

      let feedbackPoint = pointerMode == .direct ? point : layout.viewPoint(forNormalized: cursor)
      if isHoldArmed {
        click(.right, at: cursor)
        feedbackView.endHold()
        showRipple(.secondary, at: feedbackPoint)
      } else if pressStartTime != nil,
                distance(point, pressStartLocation) < Self.tapMaxMovement {
        // A mostly-stationary touch released before the hold engaged is a click
        // at wherever the cursor is: the touch location in direct mode, or the
        // trackpad's last position in trackpad mode. There's deliberately no
        // upper time limit short of the hold: a careful press that lasts a
        // little longer is still a click, never nothing.
        showRipple(.primary, at: feedbackPoint)
        if pointerMode == .trackpad && !instantTrackpadClicks {
          tapClick(at: point)
        } else {
          click(.left, at: cursor)
        }
      } else {
        feedbackView.endHold()
        flushPendingTapClick()
      }

    case .cancelled, .failed:
      // Usually a second finger landing: that's a two-finger gesture, not a click.
      endTouchBoostSoon()
      flushPendingTapClick()
      cancelPress()
      if pointerMode == .trackpad { feedbackView.hidePointer(after: 0.2) }

    default:
      break
    }
  }

  private func handlePanTouch(_ gesture: UILongPressGestureRecognizer, at point: CGPoint) {
    switch gesture.state {
    case .began:
      lastTouchLocation = point
    case .changed:
      let translation = CGSize(width: point.x - lastTouchLocation.x, height: point.y - lastTouchLocation.y)
      offset = layout.panned(by: translation).offset
      lastTouchLocation = point
      applyLayout()
    default:
      break
    }
  }

  private func moveCursor(to point: CGPoint) {
    switch pointerMode {
    case .direct:
      cursor = layout.clampedNormalizedPoint(for: point)
    case .trackpad:
      let translation = CGSize(width: point.x - lastTouchLocation.x, height: point.y - lastTouchLocation.y)
      let local = layout.unrotatedDelta(translation)
      let size = layout.videoViewSize
      guard size.width > 0, size.height > 0 else { return }
      let now = CACurrentMediaTime()
      let interval = now - lastMoveTime
      lastMoveTime = now
      let gain = acceleration.gain(for: translation, interval: interval)
      let sensitivity = gain * Self.trackpadBaseScale * pointerSpeed
      lastTrackpadGain = sensitivity
      cursor = CGPoint(
        x: min(max(cursor.x + local.width * sensitivity / size.width, 0), 1),
        y: min(max(cursor.y + local.height * sensitivity / size.height, 0), 1)
      )
    }
  }

  private func startHoldTimer(at point: CGPoint) {
    holdTimer?.invalidate()
    let ringPoint = pointerMode == .direct ? point : layout.viewPoint(forNormalized: cursor)
    if showsTouchFeedback {
      feedbackView.beginHold(at: ringPoint, delay: 0.15, duration: Self.holdEngageDelay)
    }
    holdTimer = Timer.scheduledTimer(withTimeInterval: Self.holdEngageDelay, repeats: false) { [weak self] _ in
      self?.armHold()
    }
  }

  private func armHold() {
    guard pressStartTime != nil, heldButtons.isEmpty,
          distance(lastTouchLocation, pressStartLocation) < Self.holdMovementTolerance else { return }
    isHoldArmed = true
    feedbackView.armHold()
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    session?.toasts.show(
      "Release to right-click",
      detail: pointerMode == .trackpad && !instantTrackpadClicks ? "To drag, tap, then touch and drag" : "Or move to drag",
      systemImage: "cursorarrow.click.2",
      duration: .seconds(1.2)
    )
  }

  private func cancelHoldTimer() {
    holdTimer?.invalidate()
    holdTimer = nil
    if !isHoldArmed { feedbackView.endHold() }
  }

  /// Abandons the current press without clicking, releasing any held button.
  private func cancelPress() {
    stopEdgePan()
    holdTimer?.invalidate()
    holdTimer = nil
    if !heldButtons.isEmpty {
      heldButtons = []
      sendPointer(at: cursor, buttons: [])
    }
    feedbackView.endHold()
    resetPressState()
  }

  private func resetPressState() {
    pressStartTime = nil
    isHoldArmed = false
    isPointerPress = false
    isTapDragTouch = false
  }

  private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    hypot(a.x - b.x, a.y - b.y)
  }

  @objc private func handleTwoFingerPan(_ gesture: UIPanGestureRecognizer) {
    onInteraction?()
    switch gesture.state {
    case .began:
      stopMomentum()
      startTouchBoost()
      flushPendingTapClick()
      scrollAccumulator = 0
      twoFingerPanScrolled = false
      gesture.setTranslation(.zero, in: self)
    case .changed:
      let translation = gesture.translation(in: self)
      gesture.setTranslation(.zero, in: self)
      // Pinch already moves the picture with the fingers.
      guard pinch.state != .began, pinch.state != .changed else { return }

      var remaining = CGSize(width: translation.x, height: translation.y)
      if layout.canPan {
        // A picture bigger than the view pans first; whatever the edge stops
        // turns into scrolling, so you can reach every corner and still scroll.
        let result = layout.panned(by: remaining)
        offset = result.offset
        remaining = result.overflow
        applyLayout()
      }
      guard !reframesOnly else { return }
      twoFingerPanScrolled = remaining != .zero
      scroll(byViewDelta: remaining, accumulator: &scrollAccumulator)
    case .ended:
      endTouchBoostSoon()
      // A flick keeps scrolling and slows to a stop, like on a Mac trackpad.
      guard twoFingerPanScrolled, !reframesOnly,
            pinch.state != .began, pinch.state != .changed else { return }
      let velocity = gesture.velocity(in: self)
      if momentum.start(with: CGVector(dx: velocity.x, dy: velocity.y)) {
        startMomentum()
      }
    default:
      break
    }
  }

  // MARK: Scroll momentum

  private func startMomentum() {
    momentumLink?.invalidate()
    lastMomentumTick = CACurrentMediaTime()
    let link = CADisplayLink(target: self, selector: #selector(stepMomentum))
    link.add(to: .main, forMode: .common)
    momentumLink = link
  }

  private func stopMomentum() {
    momentum.stop()
    momentumLink?.invalidate()
    momentumLink = nil
  }

  @objc private func stepMomentum(_ link: CADisplayLink) {
    let now = CACurrentMediaTime()
    let moved = momentum.step(interval: now - lastMomentumTick)
    lastMomentumTick = now
    scroll(byViewDelta: moved, accumulator: &scrollAccumulator)
    if !momentum.isActive { stopMomentum() }
  }

  // MARK: Trackpad taps

  /// A trackpad tap clicks a moment later, unless the next touch lands
  /// quickly and drags, in which case it becomes that drag's button press.
  private func tapClick(at point: CGPoint) {
    let now = CACurrentMediaTime()
    if isTapDragTouch, let owed = pendingTapCursor {
      // The second tap of a double-tap: both clicks now, back to back.
      pendingTapCursor = nil
      click(.left, at: owed)
      let target = cursor
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
        self?.click(.left, at: target)
      }
      tapDrag.recordTap(at: point, time: now)
      return
    }
    flushPendingTapClick()
    pendingTapCursor = cursor
    tapDrag.recordTap(at: point, time: now)
    let work = DispatchWorkItem { [weak self] in self?.flushPendingTapClick() }
    pendingTapClick = work
    DispatchQueue.main.asyncAfter(deadline: .now() + TapDragDetector.window, execute: work)
  }

  /// Sends a held-back tap click now, if there is one.
  private func flushPendingTapClick() {
    pendingTapClick?.cancel()
    pendingTapClick = nil
    guard let owed = pendingTapCursor else { return }
    pendingTapCursor = nil
    click(.left, at: owed)
  }

  private func showPointerDot(at normalized: CGPoint? = nil) {
    guard showsTouchFeedback, pointerMode == .trackpad else { return }
    feedbackView.showPointer(at: layout.viewPoint(forNormalized: normalized ?? cursor), pressed: !heldButtons.isEmpty)
  }

  // MARK: Low latency

  /// Where the pointer will be a frame from now, from iOS's touch prediction,
  /// or the real cursor when prediction is off or has nothing sensible.
  private func leadingCursor(from point: CGPoint) -> CGPoint {
    guard predictsTouches, let predicted = primaryTouch.predictedLocation else { return cursor }
    let lead = CGSize(width: predicted.x - point.x, height: predicted.y - point.y)
    // A prediction is a few points ahead; anything far off is noise.
    guard hypot(lead.width, lead.height) <= 48 else { return cursor }
    switch pointerMode {
    case .direct:
      return layout.clampedNormalizedPoint(for: predicted)
    case .trackpad:
      let local = layout.unrotatedDelta(lead)
      let size = layout.videoViewSize
      guard size.width > 0, size.height > 0 else { return cursor }
      return CGPoint(
        x: min(max(cursor.x + local.width * lastTrackpadGain / size.width, 0), 1),
        y: min(max(cursor.y + local.height * lastTrackpadGain / size.height, 0), 1)
      )
    }
  }

  /// Runs the display at its top refresh rate while touching. On ProMotion
  /// screens that delivers touches every 8 ms instead of 16, and does it in
  /// Standard mode too, not just Ultra. Skipped in Low Power Mode.
  private func startTouchBoost() {
    touchBoostEnd?.cancel()
    touchBoostEnd = nil
    guard touchBoostLink == nil, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
    let maximum = Float(window?.screen.maximumFramesPerSecond ?? 60)
    guard maximum > 60 else { return }
    let link = CADisplayLink(target: self, selector: #selector(highFrameRateTick))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, maximum), maximum: maximum, preferred: maximum)
    link.add(to: .main, forMode: .common)
    touchBoostLink = link
  }

  /// Keeps the boost a moment after lifting, for the next touch and a scroll's glide.
  private func endTouchBoostSoon() {
    touchBoostEnd?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.stopTouchBoost() }
    touchBoostEnd = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
  }

  private func stopTouchBoost() {
    touchBoostEnd?.cancel()
    touchBoostEnd = nil
    touchBoostLink?.invalidate()
    touchBoostLink = nil
  }

  @objc private func handlePointerScroll(_ gesture: UIPanGestureRecognizer) {
    switch gesture.state {
    case .began:
      pointerScrollAccumulator = 0
      gesture.setTranslation(.zero, in: self)
    case .changed:
      let translation = gesture.translation(in: self)
      gesture.setTranslation(.zero, in: self)
      scroll(byViewDelta: CGSize(width: translation.x, height: translation.y), accumulator: &pointerScrollAccumulator)
    default:
      break
    }
  }

  private func scroll(byViewDelta delta: CGSize, accumulator: inout CGFloat) {
    // Rotate the gesture into the remote screen's axes so scrolling still follows
    // the content when the view is turned sideways.
    accumulator += layout.unrotatedDelta(delta).height
    let pointsPerClick = Self.pointsPerScrollClick / max(pointerSpeed, 0.1)
    let clicks = Int((accumulator / pointsPerClick).rounded(.towardZero))
    guard clicks != 0 else { return }
    accumulator -= CGFloat(clicks) * pointsPerClick
    // Dragging the content up scrolls down, matching every other touch surface.
    input?.sendWheel(clicks)
  }

  @objc private func handleHover(_ gesture: UIHoverGestureRecognizer) {
    guard !isObserveOnly else { return }
    switch gesture.state {
    case .began, .changed:
      guard let normalized = layout.normalizedPoint(for: gesture.location(in: self)) else { return }
      cursor = normalized
      sendPointer(at: cursor, buttons: heldButtons)
    default:
      break
    }
  }

  @objc private func handleSecondaryClick(_ gesture: UITapGestureRecognizer) {
    onInteraction?()
    guard let normalized = layout.normalizedPoint(for: gesture.location(in: self)) else { return }
    cursor = normalized
    click(.right, at: cursor)
  }

  @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
    onInteraction?()
    switch gesture.state {
    case .began:
      stopMomentum()
      zoomAtPinchStart = zoom
      offsetAtPinchStart = offset
      cancelPress()
    case .changed:
      zoom = min(max(zoomAtPinchStart * gesture.scale, 1), Self.maximumZoom)
      // Zoom around the fingers, so what's under them stays under them.
      offset = layout.anchoredOffset(
        anchor: gesture.location(in: self),
        startZoom: zoomAtPinchStart,
        startOffset: offsetAtPinchStart
      )
      applyLayout()
    case .ended, .cancelled:
      if zoom <= 1.04 {
        zoom = 1
        offset = .zero
        animateLayout()
      }
    default:
      break
    }
  }

  // MARK: - Sending input

  private func sendPointer(at normalized: CGPoint, buttons: HIDService.MouseButton) {
    guard !isObserveOnly else { return }
    let coordinates = ScreenLayout.absoluteCoordinates(for: normalized)
    input?.sendPointer(x: coordinates.x, y: coordinates.y, buttons: buttons)
    updateCursorBand()
  }

  private func click(_ button: HIDService.MouseButton, at normalized: CGPoint) {
    guard !isObserveOnly else { return }
    sendPointer(at: normalized, buttons: button)
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
      self?.sendPointer(at: normalized, buttons: [])
    }
  }

  private func showRipple(_ kind: TouchFeedbackView.Ripple, at point: CGPoint) {
    guard showsTouchFeedback else { return }
    feedbackView.ripple(at: point, kind: kind)
  }
}

/// The single-finger recognizer, which also keeps iOS's predicted position for
/// the touch, about one frame ahead of where the finger was last sampled.
final class PredictiveTouchRecognizer: UILongPressGestureRecognizer {
  private(set) var predictedLocation: CGPoint?

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
    predictedLocation = nil
    super.touchesBegan(touches, with: event)
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
    // Read before the action runs, which UIKit sends once this event is handled.
    if let touch = touches.first, let view, let predicted = event.predictedTouches(for: touch)?.last {
      predictedLocation = predicted.location(in: view)
    } else {
      predictedLocation = nil
    }
    super.touchesMoved(touches, with: event)
  }

  override func reset() {
    super.reset()
    predictedLocation = nil
  }
}
