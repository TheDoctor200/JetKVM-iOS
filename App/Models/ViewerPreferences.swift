import Foundation

/// Per-device viewing preferences: how the remote screen is rotated and fitted,
/// how touches drive the pointer, and which computer is on the other end. Stored
/// so a screen that needs rotating stays rotated the next time you connect.
@Observable
final class ViewerPreferences {
  let deviceID: String

  var rotation: ScreenRotation {
    didSet { persist() }
  }
  var fitMode: VideoFitMode {
    didSet { persist() }
  }
  var pointerMode: PointerMode {
    didSet { persist() }
  }
  /// Operating system of the host, used to pick the right shortcut keys.
  var hostPlatform: HostPlatform {
    didSet { persist() }
  }
  /// View-only mode: the picture stays live but no input reaches the host.
  var isObserveOnly: Bool {
    didSet {
      if !isApplyingOneTimeMode { savedObserveOnly = nil }
      persist()
    }
  }
  /// Multiplier applied to trackpad pointer movement and two-finger scrolling.
  var pointerSpeed: Double {
    didSet { persist() }
  }
  var showsPerformanceOverlay: Bool {
    didSet { persist() }
  }
  /// Ripples and hold rings drawn where you touch.
  var showsTouchFeedback: Bool {
    didSet { persist() }
  }
  /// Sends the pointer about a frame ahead of your finger, using iOS's own
  /// touch prediction, to make up for some of the trip to the computer.
  var predictsTouches: Bool {
    didSet { persist() }
  }
  /// Trackpad taps click at once instead of waiting a moment to see whether a
  /// drag follows. Dragging is then touch and hold, then drag.
  var instantTrackpadClicks: Bool {
    didSet { persist() }
  }
  /// A picture bigger than the screen pans by itself to keep the cursor in view.
  var followsCursor: Bool {
    didSet { persist() }
  }
  /// The floating controls turn with the picture when it's rotated, for holding
  /// a phone sideways with rotation lock on.
  var controlsFollowRotation: Bool {
    didSet { persist() }
  }
  /// Standard, or Ultra Performance: high-quality low-latency streaming over mobile data & Wi-Fi.
  var performanceMode: StreamPerformanceMode {
    didSet {
      if !isApplyingOneTimeMode {
        hasExplicitPerformanceMode = true
        savedPerformanceMode = nil
      }
      persist()
    }
  }

  private var hasExplicitPerformanceMode = false

  /// What was saved before a one-time connect mode changed these, written in
  /// their place until you change them yourself during the session.
  @ObservationIgnored private var savedObserveOnly: Bool?
  @ObservationIgnored private var savedPerformanceMode: StreamPerformanceMode??
  @ObservationIgnored private var isApplyingOneTimeMode = false

  static let pointerSpeedRange: ClosedRange<Double> = 0.4...3

  init(deviceID: String) {
    self.deviceID = deviceID
    let stored = ViewerPreferences.stored(for: deviceID)
    rotation = stored.rotation
    fitMode = stored.fitMode
    pointerMode = stored.pointerMode
    hostPlatform = stored.hostPlatform
    isObserveOnly = stored.isObserveOnly
    pointerSpeed = stored.pointerSpeed
    showsPerformanceOverlay = stored.showsPerformanceOverlay
    showsTouchFeedback = stored.showsTouchFeedback
    predictsTouches = stored.predictsTouches
    instantTrackpadClicks = stored.instantTrackpadClicks
    followsCursor = stored.followsCursor
    controlsFollowRotation = stored.controlsFollowRotation
    if let explicitMode = stored.performanceMode {
      performanceMode = explicitMode
      hasExplicitPerformanceMode = true
    } else {
      performanceMode = ViewerPreferences.appDefaultPerformanceMode
      hasExplicitPerformanceMode = false
    }
  }

  /// Starts this session in `mode` without changing what's saved for the device.
  func apply(_ mode: ConnectMode) {
    isApplyingOneTimeMode = true
    defer { isApplyingOneTimeMode = false }
    switch mode {
    case .saved:
      break
    case .ultraPerformance:
      guard performanceMode != .ultra else { return }
      savedPerformanceMode = .some(hasExplicitPerformanceMode ? performanceMode : nil)
      performanceMode = .ultra
    case .observe:
      guard !isObserveOnly else { return }
      savedObserveOnly = false
      isObserveOnly = true
    }
  }

  func rotateClockwise() {
    rotation = rotation.next
  }

  /// Steps through fit, fill, and actual size.
  func toggleFitMode() {
    fitMode = fitMode.next
  }

  // MARK: - Persistence

  private struct Stored: Codable {
    var rotation: ScreenRotation = .none
    var fitMode: VideoFitMode = .fit
    var pointerMode: PointerMode = .direct
    var hostPlatform: HostPlatform = .windows
    var isObserveOnly = false
    var pointerSpeed = 1.0
    var showsPerformanceOverlay = false
    var showsTouchFeedback = true
    var predictsTouches = true
    var instantTrackpadClicks = false
    var followsCursor = false
    var controlsFollowRotation = true
    var performanceMode: StreamPerformanceMode? = nil

    init() {}

    init(
      rotation: ScreenRotation,
      fitMode: VideoFitMode,
      pointerMode: PointerMode,
      hostPlatform: HostPlatform,
      isObserveOnly: Bool,
      pointerSpeed: Double,
      showsPerformanceOverlay: Bool,
      showsTouchFeedback: Bool,
      predictsTouches: Bool,
      instantTrackpadClicks: Bool,
      followsCursor: Bool,
      controlsFollowRotation: Bool,
      performanceMode: StreamPerformanceMode?
    ) {
      self.rotation = rotation
      self.fitMode = fitMode
      self.pointerMode = pointerMode
      self.hostPlatform = hostPlatform
      self.isObserveOnly = isObserveOnly
      self.pointerSpeed = pointerSpeed
      self.showsPerformanceOverlay = showsPerformanceOverlay
      self.showsTouchFeedback = showsTouchFeedback
      self.predictsTouches = predictsTouches
      self.instantTrackpadClicks = instantTrackpadClicks
      self.followsCursor = followsCursor
      self.controlsFollowRotation = controlsFollowRotation
      self.performanceMode = performanceMode
    }

    /// Every field is optional on the way in, so preferences saved by an older
    /// version of the app keep their values instead of resetting.
    init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      let defaults = Stored()
      rotation = (try? container.decodeIfPresent(ScreenRotation.self, forKey: .rotation)) ?? defaults.rotation
      fitMode = (try? container.decodeIfPresent(VideoFitMode.self, forKey: .fitMode)) ?? defaults.fitMode
      pointerMode = (try? container.decodeIfPresent(PointerMode.self, forKey: .pointerMode)) ?? defaults.pointerMode
      hostPlatform = (try? container.decodeIfPresent(HostPlatform.self, forKey: .hostPlatform)) ?? defaults.hostPlatform
      isObserveOnly = (try? container.decodeIfPresent(Bool.self, forKey: .isObserveOnly)) ?? defaults.isObserveOnly
      pointerSpeed = (try? container.decodeIfPresent(Double.self, forKey: .pointerSpeed)) ?? defaults.pointerSpeed
      showsPerformanceOverlay = (try? container.decodeIfPresent(Bool.self, forKey: .showsPerformanceOverlay)) ?? defaults.showsPerformanceOverlay
      showsTouchFeedback = (try? container.decodeIfPresent(Bool.self, forKey: .showsTouchFeedback)) ?? defaults.showsTouchFeedback
      predictsTouches = (try? container.decodeIfPresent(Bool.self, forKey: .predictsTouches)) ?? defaults.predictsTouches
      instantTrackpadClicks = (try? container.decodeIfPresent(Bool.self, forKey: .instantTrackpadClicks)) ?? defaults.instantTrackpadClicks
      followsCursor = (try? container.decodeIfPresent(Bool.self, forKey: .followsCursor)) ?? defaults.followsCursor
      controlsFollowRotation = (try? container.decodeIfPresent(Bool.self, forKey: .controlsFollowRotation)) ?? defaults.controlsFollowRotation
      performanceMode = try? container.decodeIfPresent(StreamPerformanceMode.self, forKey: .performanceMode)
    }
  }

  private static var appDefaultPerformanceMode: StreamPerformanceMode {
    guard let raw = UserDefaults.standard.string(forKey: "jetkvm_default_performance_mode"),
          let mode = StreamPerformanceMode(rawValue: raw) else {
      return .standard
    }
    return mode
  }

  private static func key(for deviceID: String) -> String {
    "jetkvm_viewer_prefs_\(deviceID)"
  }

  private static func stored(for deviceID: String) -> Stored {
    guard let data = UserDefaults.standard.data(forKey: key(for: deviceID)),
          let decoded = try? JSONDecoder().decode(Stored.self, from: data) else { return Stored() }
    return decoded
  }

  private func persist() {
    let stored = Stored(
      rotation: rotation,
      fitMode: fitMode,
      pointerMode: pointerMode,
      hostPlatform: hostPlatform,
      isObserveOnly: savedObserveOnly ?? isObserveOnly,
      pointerSpeed: pointerSpeed,
      showsPerformanceOverlay: showsPerformanceOverlay,
      showsTouchFeedback: showsTouchFeedback,
      predictsTouches: predictsTouches,
      instantTrackpadClicks: instantTrackpadClicks,
      followsCursor: followsCursor,
      controlsFollowRotation: controlsFollowRotation,
      performanceMode: savedPerformanceMode ?? (hasExplicitPerformanceMode ? performanceMode : nil)
    )
    guard let data = try? JSONEncoder().encode(stored) else { return }
    UserDefaults.standard.set(data, forKey: ViewerPreferences.key(for: deviceID))
  }
}
