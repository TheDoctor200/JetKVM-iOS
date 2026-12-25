import CoreGraphics
import Foundation
import Testing
@testable import JetKVMCore

/// Covers the control features added for touch and keyboard: host-specific
/// shortcuts, actual-pixel sizing, panning that spills into scrolling, zooming
/// around the fingers, and preferences surviving an app update.
@Suite("Device control")
struct DeviceControlTests {
  private let phone = CGSize(width: 400, height: 800)
  private let desktop = CGSize(width: 1920, height: 1080)

  // MARK: - Host shortcuts

  @Test("Every host maps all four desktop gestures to a shortcut", arguments: HostPlatform.allCases)
  func gesturesHaveShortcuts(platform: HostPlatform) {
    for gesture in [TouchGestureShortcut.previousDesktop, .nextDesktop, .overview, .showDesktop] {
      #expect(platform.shortcut(for: gesture) != nil)
    }
  }

  @Test("Shortcut identifiers are unique per host", arguments: HostPlatform.allCases)
  func shortcutIDsAreUnique(platform: HostPlatform) {
    let ids = platform.shortcuts.map(\.id)
    #expect(Set(ids).count == ids.count)
  }

  @Test("Switching desktops uses each host's own combination")
  func desktopSwitchCombos() {
    let mac = HostPlatform.mac.shortcut(for: .nextDesktop)
    #expect(mac?.modifier == .leftCtrl)
    #expect(mac?.key == .rightArrow)

    let windows = HostPlatform.windows.shortcut(for: .nextDesktop)
    #expect(windows?.modifier == [.leftMeta, .leftCtrl])
    #expect(windows?.key == .rightArrow)
  }

  @Test("Copy uses Command on a Mac and Control elsewhere")
  func editingModifier() {
    #expect(HostPlatform.mac.shortcuts.first { $0.id == "edit.copy" }?.modifier == .leftMeta)
    #expect(HostPlatform.windows.shortcuts.first { $0.id == "edit.copy" }?.modifier == .leftCtrl)
    #expect(HostPlatform.linux.shortcuts.first { $0.id == "edit.copy" }?.modifier == .leftCtrl)
  }

  // MARK: - Layout

  @Test("Actual pixels shows one remote pixel per device pixel")
  func actualPixels() {
    let layout = ScreenLayout(containerSize: phone, videoSize: desktop, fitMode: .actual, pixelsPerPoint: 3)
    #expect(abs(layout.baseDisplaySize.width - 640) < 0.001)
    #expect(abs(layout.baseDisplaySize.height - 360) < 0.001)
    #expect(layout.canPan)
  }

  @Test("Fit cycles through fill and actual size back to fit")
  func fitModeCycle() {
    #expect(VideoFitMode.fit.next == .fill)
    #expect(VideoFitMode.fill.next == .actual)
    #expect(VideoFitMode.actual.next == .fit)
  }

  @Test("A normalized point maps to the view and back at every rotation", arguments: ScreenRotation.allCases)
  func viewPointRoundTrip(rotation: ScreenRotation) throws {
    let layout = ScreenLayout(
      containerSize: phone,
      videoSize: desktop,
      rotation: rotation,
      zoom: 1.5,
      offset: CGSize(width: 20, height: -10)
    )
    let original = CGPoint(x: 0.3, y: 0.7)
    let onScreen = layout.viewPoint(forNormalized: original)
    let back = try #require(layout.normalizedPoint(for: onScreen))
    #expect(abs(back.x - original.x) < 0.0001)
    #expect(abs(back.y - original.y) < 0.0001)
  }

  @Test("A two-finger drag pans to the edge, then the rest becomes scrolling")
  func panSpillsIntoScroll() {
    let layout = ScreenLayout(containerSize: phone, videoSize: desktop, fitMode: .fill, zoom: 1)
    // Fill on a tall viewport: 1422×800, so 511 points of horizontal room each way.
    let result = layout.panned(by: CGSize(width: 0, height: 50))
    #expect(result.offset.height == 0)
    #expect(result.overflow.height == 50)

    let sideways = layout.panned(by: CGSize(width: 600, height: 0))
    #expect(sideways.offset.width < 600)
    #expect(sideways.overflow.width > 0)
  }

  @Test("Zooming keeps the point under the fingers in place")
  func anchoredZoom() throws {
    let start = ScreenLayout(containerSize: phone, videoSize: desktop, fitMode: .fill, zoom: 1)
    let anchor = CGPoint(x: 100, y: 400)
    let before = try #require(start.normalizedPoint(for: anchor))

    var zoomed = start
    zoomed.zoom = 2
    zoomed.offset = zoomed.anchoredOffset(anchor: anchor, startZoom: 1, startOffset: .zero)
    let after = try #require(zoomed.normalizedPoint(for: anchor))

    #expect(abs(after.x - before.x) < 0.0001)
    #expect(abs(after.y - before.y) < 0.0001)
  }

  // MARK: - Preferences

  @Test("New settings persist alongside the old ones")
  func newPreferencesPersist() {
    let deviceID = "control-\(UUID().uuidString)"
    defer { UserDefaults.standard.removeObject(forKey: "jetkvm_viewer_prefs_\(deviceID)") }

    let preferences = ViewerPreferences(deviceID: deviceID)
    preferences.hostPlatform = .mac
    preferences.isObserveOnly = true
    preferences.pointerSpeed = 2
    preferences.showsPerformanceOverlay = true

    let reloaded = ViewerPreferences(deviceID: deviceID)
    #expect(reloaded.hostPlatform == .mac)
    #expect(reloaded.isObserveOnly)
    #expect(reloaded.pointerSpeed == 2)
    #expect(reloaded.showsPerformanceOverlay)
  }

  @Test("Preferences saved before these settings existed keep their values")
  func legacyPreferencesDecode() throws {
    let deviceID = "legacy-\(UUID().uuidString)"
    let key = "jetkvm_viewer_prefs_\(deviceID)"
    defer { UserDefaults.standard.removeObject(forKey: key) }

    let legacy = #"{"rotation":90,"fitMode":"fill","pointerMode":"trackpad"}"#
    UserDefaults.standard.set(Data(legacy.utf8), forKey: key)

    let preferences = ViewerPreferences(deviceID: deviceID)
    #expect(preferences.rotation == .quarter)
    #expect(preferences.fitMode == .fill)
    #expect(preferences.pointerMode == .trackpad)
    #expect(preferences.hostPlatform == .windows)
    #expect(preferences.showsTouchFeedback)
  }

  // MARK: - Diagnostics

  @Test("Packet loss is the share of packets that never arrived")
  func packetLoss() {
    var diagnostics = ConnectionDiagnostics()
    diagnostics.packetsReceived = 990
    diagnostics.packetsLost = 10
    #expect(abs(diagnostics.packetLossRatio - 0.01) < 0.0001)

    diagnostics.localCandidateType = "host"
    diagnostics.remoteCandidateType = "host"
    #expect(diagnostics.shortRouteLabel == "Local")
    diagnostics.remoteCandidateType = "relay"
    #expect(diagnostics.shortRouteLabel == "Relay")
  }
}

/// The controls turn with the picture for a phone held sideways, so touch zones,
/// safe-area insets, and the cursor band all have to be judged in that turned space.
@Suite("Rotated control space")
struct ControlSpaceTests {
  private let phone = CGSize(width: 400, height: 800)

  @Test("A quarter turn swaps the control space's width and height")
  func turnedSize() {
    #expect(ControlSpace(screenSize: phone, rotation: .quarter).size == CGSize(width: 800, height: 400))
    #expect(ControlSpace(screenSize: phone, rotation: .half).size == phone)
  }

  @Test("After a quarter turn clockwise, the screen's right edge is the controls' top")
  func quarterTurnEdges() {
    let space = ControlSpace(screenSize: phone, rotation: .quarter)
    // The top-right corner of the screen is the controls' top-left.
    #expect(space.controlPoint(for: CGPoint(x: 400, y: 0)) == CGPoint(x: 0, y: 0))
    // A point near the screen's right edge is near the controls' top.
    #expect(space.band(for: CGPoint(x: 390, y: 400), bandHeight: 100) == .top)
    #expect(space.band(for: CGPoint(x: 10, y: 400), bandHeight: 100) == .bottom)
    #expect(space.band(for: CGPoint(x: 200, y: 400), bandHeight: 100) == .middle)
  }

  @Test("Every corner maps to a corner of the turned space", arguments: ScreenRotation.allCases)
  func cornersStayCorners(rotation: ScreenRotation) {
    let space = ControlSpace(screenSize: phone, rotation: rotation)
    let size = space.size
    let corners: Set<String> = ["0,0", "\(Int(size.width)),0", "0,\(Int(size.height))", "\(Int(size.width)),\(Int(size.height))"]
    for corner in [CGPoint(x: 0, y: 0), CGPoint(x: 400, y: 0), CGPoint(x: 0, y: 800), CGPoint(x: 400, y: 800)] {
      let mapped = space.controlPoint(for: corner)
      #expect(corners.contains("\(Int(mapped.x)),\(Int(mapped.y))"))
    }
  }

  @Test("Safe-area insets move to the turned edges")
  func insetsFollowRotation() {
    let notchAndHomeBar = EdgeInsetValues(top: 59, leading: 0, bottom: 34, trailing: 0)
    let quarter = ControlSpace(screenSize: phone, rotation: .quarter).controlInsets(notchAndHomeBar)
    // Turned clockwise, the notch (screen top) is on the controls' left.
    #expect(quarter == EdgeInsetValues(top: 0, leading: 59, bottom: 0, trailing: 34))
    let threeQuarter = ControlSpace(screenSize: phone, rotation: .threeQuarter).controlInsets(notchAndHomeBar)
    #expect(threeQuarter == EdgeInsetValues(top: 0, leading: 34, bottom: 0, trailing: 59))
  }

  @Test("Follow-cursor settings persist")
  func followPreferencesPersist() {
    let deviceID = "follow-\(UUID().uuidString)"
    defer { UserDefaults.standard.removeObject(forKey: "jetkvm_viewer_prefs_\(deviceID)") }
    let preferences = ViewerPreferences(deviceID: deviceID)
    #expect(preferences.followsCursor == false)
    #expect(preferences.controlsFollowRotation)
    preferences.followsCursor = true
    preferences.controlsFollowRotation = false
    let reloaded = ViewerPreferences(deviceID: deviceID)
    #expect(reloaded.followsCursor)
    #expect(reloaded.controlsFollowRotation == false)
  }
}

@Suite("Performance Mode")
struct PerformanceModeTests {
  @Test("Initial quality targets crisp high-quality streaming on Wi-Fi, mobile data, and Low Data Mode")
  func initialQualityByLink() {
    #expect(UltraPerformanceMonitor.initialQuality(for: .wifi, adaptToMobileData: true) == 0.95)
    #expect(UltraPerformanceMonitor.initialQuality(for: .cellular, adaptToMobileData: true) == 0.75)
    #expect(UltraPerformanceMonitor.initialQuality(for: .lowData, adaptToMobileData: true) == 0.65)
    #expect(UltraPerformanceMonitor.initialQuality(for: .lowData, adaptToMobileData: false) == 0.95)
  }

  @Test("Adapts downward on sustained packet loss and recovers on clean link")
  func congestionAndRecovery() {
    var monitor = UltraPerformanceMonitor()
    _ = monitor.prime(link: .cellular, adaptToMobileData: true)
    #expect(monitor.currentQuality == 0.75)

    // Baseline sample
    _ = monitor.record(.init(packetsReceived: 100, packetsLost: 0, roundTripMs: 40, link: .cellular))

    // 3 consecutive lossy windows (>2.5% loss) step quality down by 0.15
    var decisions: [UltraPerformanceMonitor.Decision] = []
    for i in 1...3 {
      decisions += monitor.record(.init(
        packetsReceived: Int64(100 + i * 100),
        packetsLost: Int64(i * 6),
        roundTripMs: 50,
        link: .cellular
      ))
    }
    #expect(decisions.contains(.setQuality(0.60, reason: .networkCongestion)))

    // 8 consecutive clean windows step quality back up toward cellular ceiling
    var recovery: [UltraPerformanceMonitor.Decision] = []
    for i in 1...8 {
      recovery += monitor.record(.init(
        packetsReceived: Int64(400 + i * 100),
        packetsLost: 18,
        roundTripMs: 45,
        link: .cellular
      ))
    }
    #expect(recovery.contains(.setQuality(0.70, reason: .linkImproved)))
  }

  @Test("Low Data Mode caps below Wi-Fi while still delivering sharp quality")
  func lowDataCeiling() {
    let lowDataMax = UltraPerformanceMonitor.ceilingQuality(
      for: .lowData,
      adaptToMobileData: true,
      isThrottled: false
    )
    let wifiMax = UltraPerformanceMonitor.ceilingQuality(
      for: .wifi,
      adaptToMobileData: true,
      isThrottled: false
    )
    #expect(lowDataMax == 0.80)
    #expect(wifiMax == 1.0)
  }

  @Test("ViewerPreferences inherits app default performance mode unless explicitly overridden")
  func viewerInheritsDefaultPerformanceMode() {
    let defaultKey = "jetkvm_default_performance_mode"
    let previousDefault = UserDefaults.standard.string(forKey: defaultKey)
    let deviceID = "perf-\(UUID().uuidString)"
    defer {
      UserDefaults.standard.removeObject(forKey: "jetkvm_viewer_prefs_\(deviceID)")
      if let previousDefault {
        UserDefaults.standard.set(previousDefault, forKey: defaultKey)
      } else {
        UserDefaults.standard.removeObject(forKey: defaultKey)
      }
    }

    UserDefaults.standard.set(StreamPerformanceMode.ultra.rawValue, forKey: defaultKey)
    let inherited = ViewerPreferences(deviceID: deviceID)
    #expect(inherited.performanceMode == .ultra)

    inherited.performanceMode = .standard
    let overridden = ViewerPreferences(deviceID: deviceID)
    #expect(overridden.performanceMode == .standard)
  }
}

/// Text typed through the KVM has to use the keys that make each character on
/// the computer's layout, not the US positions.
@Suite("Keyboard layouts")
struct KeyboardLayoutTests {
  @Test("The firmware's layout code picks the layout")
  func deviceCodes() {
    #expect(KeyboardLayout(deviceCode: "de-DE") == .german)
    #expect(KeyboardLayout(deviceCode: "de-CH") == .german)
    #expect(KeyboardLayout(deviceCode: "en-US") == .usEnglish)
    #expect(KeyboardLayout(deviceCode: "") == .usEnglish)
  }

  @Test("German swaps Y and Z")
  func qwertz() {
    #expect(KeyboardLayout.german.keystrokes(for: "z") == [.init(key: .y)])
    #expect(KeyboardLayout.german.keystrokes(for: "Y") == [.init(key: .z, modifier: .leftShift)])
    #expect(KeyboardLayout.german.keystrokes(for: "a") == [.init(key: .a)])
  }

  @Test("German symbols use their own keys and AltGr")
  func germanSymbols() {
    #expect(KeyboardLayout.german.keystrokes(for: "@") == [.init(key: .q, modifier: .rightAlt)])
    #expect(KeyboardLayout.german.keystrokes(for: "/") == [.init(key: .num7, modifier: .leftShift)])
    #expect(KeyboardLayout.german.keystrokes(for: "-") == [.init(key: .slash)])
    #expect(KeyboardLayout.german.keystrokes(for: "ö") == [.init(key: .semicolon)])
    #expect(KeyboardLayout.german.keystrokes(for: "#") == [.init(key: .nonUSHash)])
    #expect(KeyboardLayout.german.keystrokes(for: "<") == [.init(key: .nonUSBackslash)])
  }

  @Test("A German Mac types @ with Option-L")
  func germanMac() {
    #expect(KeyboardLayout.german.keystrokes(for: "@", on: .mac) == [.init(key: .l, modifier: .leftAlt)])
  }

  @Test("Dead keys are followed by Space so the accent appears on its own")
  func deadKeys() {
    #expect(KeyboardLayout.german.keystrokes(for: "^") == [.init(key: .grave), .init(key: .space)])
  }

  @Test("US typing matches the original US mapping")
  func usUnchanged() {
    #expect(KeyboardLayout.usEnglish.keystrokes(for: "@") == [.init(key: .num2, modifier: .leftShift)])
    #expect(KeyboardLayout.usEnglish.keystrokes(for: "ü") == nil)
  }
}
