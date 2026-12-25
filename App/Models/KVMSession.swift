import ActivityKit
import Foundation
import UIKit

/// One live connection to a device, plus the view settings that belong to it.
@Observable
final class KVMSession {
  let device: KVMDevice
  let manager = WebRTCManager()
  let preferences: ViewerPreferences
  let toasts = SessionToastCenter()
  let snapshots = FrameSnapshotStore()
  let performance: PerformanceController
  var terminalOutput: String = ""

  /// Automatic reconnection after a dropped connection: which try this is, out of
  /// `maxReconnectAttempts`. Zero when not reconnecting.
  private(set) var reconnectAttempt = 0
  static let maxReconnectAttempts = 3

  @ObservationIgnored private var hasConnectedOnce = false
  @ObservationIgnored private var isEnding = false
  @ObservationIgnored private var reconnectTask: Task<Void, Never>?
  @ObservationIgnored private var lastAnnouncedResolution: String?
  /// Keystrokes go out strictly in order, even when several typing requests
  /// overlap (a paste while the live keyboard is in use, say).
  @ObservationIgnored private var typingTask: Task<Void, Never>?
  @ObservationIgnored private var didDisconnect = false
  @ObservationIgnored private var isInBackground = false
  @ObservationIgnored private var pausedAt: Date?
  @ObservationIgnored private var lastPreviewAt: Date?
  @ObservationIgnored private var endSessionObserver: NSObjectProtocol?

  init(device: KVMDevice, mode: ConnectMode = .saved) {
    self.device = device
    let preferences = ViewerPreferences(deviceID: device.id)
    preferences.apply(mode)
    self.preferences = preferences
    self.performance = PerformanceController(manager: manager, preferences: preferences, toasts: toasts)
    // The Live Activity's End button, which can arrive while the app is in
    // the background and the session view isn't updating.
    endSessionObserver = NotificationCenter.default.addObserver(
      forName: .jetKVMEndSessionRequested, object: nil, queue: .main
    ) { [weak self] _ in
      self?.disconnect()
    }
  }

  deinit {
    if let endSessionObserver {
      NotificationCenter.default.removeObserver(endSessionObserver)
    }
  }

  var isConnected: Bool { manager.connectionState == .connected }

  var canSendInput: Bool { isConnected && manager.isHIDReady && !preferences.isObserveOnly }

  var isReconnecting: Bool { reconnectAttempt > 0 }

  /// Time since the media connection came up, used to decide when a missing
  /// picture stops being "still starting" and becomes a fault worth naming.
  var secondsSinceConnected: TimeInterval {
    guard let connectedAt = manager.connectedAt else { return 0 }
    return Date().timeIntervalSince(connectedAt)
  }

  func connect() {
    isEnding = false
    didDisconnect = false
    manager.connect(to: device) { [weak self] text in
      DispatchQueue.main.async {
        guard let self else { return }
        self.terminalOutput += text
        // Keep the buffer from growing without bound during a long session.
        if self.terminalOutput.count > 40_000 {
          self.terminalOutput = String(self.terminalOutput.suffix(30_000))
        }
      }
    }
    startLiveActivity()
    WidgetSync.sessionStarted(deviceID: device.id)
  }

  /// A reconnect the person asked for, which starts the automatic retries over.
  func reconnect() {
    reconnectTask?.cancel()
    reconnectAttempt = 0
    isEnding = false
    snapshots.clear()
    manager.retry()
  }

  func disconnect() {
    guard !didDisconnect else { return }
    didDisconnect = true
    isEnding = true
    reconnectTask?.cancel()
    reconnectAttempt = 0
    typingTask?.cancel()
    saveScreenPreview()
    let video = manager.videoState
    WidgetSync.sessionEnded(
      deviceID: device.id,
      resolution: video.hasSignal ? "\(video.width)×\(video.height)" : nil,
      latencyMs: manager.latencyMs,
      duration: manager.connectedAt.map { Date().timeIntervalSince($0) }
    )
    endLiveActivity()
    performance.connectionDidEnd()
    manager.disconnect()
    snapshots.clear()
  }

  // MARK: - Connection events

  /// Reacts to the manager's connection state: announces it, and retries a
  /// connection that dropped after it had been working.
  func handleConnectionStateChange() {
    switch manager.connectionState {
    case .connected:
      let wasReconnecting = reconnectAttempt > 0
      reconnectTask?.cancel()
      reconnectAttempt = 0
      hasConnectedOnce = true
      performance.connectionDidBecomeReady()
      WidgetSync.sessionConnected(deviceID: device.id)
      toasts.show(
        wasReconnecting ? "Reconnected" : "Connected",
        detail: device.connectionType.displayName,
        systemImage: "checkmark.circle.fill",
        style: .success
      )
    case .disconnected, .failed:
      performance.connectionDidEnd()
      scheduleAutomaticReconnect()
    case .idle, .authenticating, .connecting:
      break
    }
    updateLiveActivity(force: true)
  }

  /// Announces a change in the host's output resolution. The first one seen is
  /// the starting point, not a change, so it's recorded silently.
  func handleVideoStateChange() {
    guard isConnected, manager.videoState.hasSignal else { return }
    // Width and height only: the frame rate in `resolutionLabel` wobbles.
    let resolution = "\(manager.videoState.width)×\(manager.videoState.height)"
    defer { lastAnnouncedResolution = resolution }
    guard let previous = lastAnnouncedResolution, previous != resolution else { return }
    toasts.show("Display changed", detail: resolution, systemImage: "display")
  }

  /// iOS pauses the stream in the background, so the Live Activity says so
  /// instead of showing a frozen "Live", and the widgets get the last screen.
  func handleEnterBackground() {
    guard !isEnding else { return }
    isInBackground = true
    pausedAt = Date()
    saveScreenPreview()
    updateLiveActivity(force: true)
  }

  /// Picks up a connection that went away while the app was in the background.
  func handleReturnToForeground() {
    if isInBackground {
      isInBackground = false
      pausedAt = nil
      updateLiveActivity(force: true)
    }
    guard hasConnectedOnce, !isEnding else { return }
    switch manager.connectionState {
    case .disconnected, .failed, .idle:
      toasts.show("Reconnecting", detail: "Picking up where you left off", systemImage: "arrow.clockwise")
      reconnect()
    default:
      break
    }
  }

  private func scheduleAutomaticReconnect() {
    // Retrying can't fix a password the device won't take; the sign-in screen asks instead.
    guard hasConnectedOnce, !isEnding, !manager.wasTakenOver, manager.passwordPrompt == nil else { return }
    guard reconnectAttempt < Self.maxReconnectAttempts else {
      reconnectAttempt = 0
      toasts.show("Couldn't reconnect", detail: "Tap Reconnect to try again", systemImage: "wifi.exclamationmark", style: .failure)
      return
    }
    reconnectAttempt += 1
    let attempt = reconnectAttempt
    toasts.show(
      "Connection lost",
      detail: "Reconnecting (\(attempt)/\(Self.maxReconnectAttempts))",
      systemImage: "wifi.slash",
      style: .warning
    )
    reconnectTask?.cancel()
    reconnectTask = Task { @MainActor [weak self] in
      // Back off a little more each time so a flapping network can settle.
      try? await Task.sleep(for: .seconds(Double(attempt) * 1.5))
      guard !Task.isCancelled, let self, !self.isEnding else { return }
      self.snapshots.clear()
      self.manager.retry()
    }
  }

  // MARK: - Input

  /// Presses a key combination on the host.
  func send(_ shortcut: RemoteShortcut) {
    guard canSendInput else {
      announceInputUnavailable()
      return
    }
    let manager = manager
    enqueueTyping {
      if let key = shortcut.key {
        await KeyboardSender.press(key, modifier: shortcut.modifier, using: manager)
      } else {
        // A modifier tapped on its own.
        manager.sendKeyboard(modifier: shortcut.modifier, keys: [])
        try? await Task.sleep(for: .milliseconds(60))
        manager.sendKeyboardRelease()
      }
    }
  }

  /// Sends the shortcut a multi-finger gesture stands for on this host.
  func perform(_ gesture: TouchGestureShortcut) {
    guard let shortcut = preferences.hostPlatform.shortcut(for: gesture) else { return }
    send(shortcut)
    toasts.show(shortcut.title, systemImage: shortcut.systemImage, duration: .seconds(1.2))
  }

  /// Types text on the host, one key at a time.
  func type(_ text: String, pressReturn: Bool = false) {
    guard canSendInput else {
      announceInputUnavailable()
      return
    }
    let manager = manager
    let layout = manager.keyboardLayout
    let platform = preferences.hostPlatform
    enqueueTyping {
      await KeyboardSender.type(text, layout: layout, platform: platform, using: manager)
      if pressReturn {
        await KeyboardSender.press(.enter, modifier: [], using: manager)
      }
    }
  }

  /// The key presses for one character on the computer's keyboard layout.
  func keystrokes(for character: Character) -> [KeyboardLayout.Keystroke]? {
    manager.keyboardLayout.keystrokes(for: character, on: preferences.hostPlatform)
  }

  /// Types a single key, with optional modifiers, from the live keyboard.
  func press(_ key: HIDKeyCode, modifier: HIDService.ModifierKey = []) {
    guard canSendInput else { return }
    let manager = manager
    enqueueTyping {
      await KeyboardSender.press(key, modifier: modifier, using: manager)
    }
  }

  /// Types this device's clipboard on the host. The host's own clipboard isn't
  /// reachable through a KVM, so typing it out is the way to "paste" across.
  func typeClipboard() {
    guard let text = UIPasteboard.general.string, !text.isEmpty else {
      toasts.show("Clipboard is empty", detail: "Copy some text first", systemImage: "doc.on.clipboard", style: .warning)
      return
    }
    let supported = text.filter { manager.keyboardLayout.canType($0) }
    type(text)
    let skipped = text.count - supported.count
    toasts.show(
      "Typing clipboard",
      detail: skipped > 0
        ? "\(supported.count) characters · \(skipped) unsupported skipped"
        : "\(supported.count) characters",
      systemImage: "doc.on.clipboard.fill",
      style: .success
    )
  }

  private func enqueueTyping(_ work: @escaping @MainActor () async -> Void) {
    let previous = typingTask
    typingTask = Task { @MainActor in
      await previous?.value
      guard !Task.isCancelled else { return }
      await work()
    }
  }

  private func announceInputUnavailable() {
    if preferences.isObserveOnly {
      toasts.show("Observe mode", detail: "Switch to Control to send input", systemImage: "eye", style: .warning)
    } else {
      toasts.show("Not ready for input", detail: "Waiting for the device's keyboard channel", systemImage: "keyboard.badge.ellipsis", style: .warning)
    }
  }

  // MARK: - Live Activity and widgets

  @ObservationIgnored private var liveActivity: Activity<KVMConnectionAttributes>?
  @ObservationIgnored private var lastActivityState: KVMConnectionAttributes.ContentState?
  @ObservationIgnored private var lastActivityPush = Date.distantPast

  /// Called with each statistics report (about once a second): keeps the Live
  /// Activity current without flooding it, and refreshes the widgets' screen
  /// picture now and then.
  func handleStatsUpdate() {
    updateLiveActivity()
    guard isConnected, !isInBackground, snapshots.hasFrame else { return }
    let now = Date()
    if let lastPreviewAt {
      guard now.timeIntervalSince(lastPreviewAt) >= 120 else { return }
    } else {
      // The first picture a few seconds in, once the screen has settled.
      guard let connectedAt = manager.connectedAt, now.timeIntervalSince(connectedAt) >= 5 else { return }
    }
    saveScreenPreview()
  }

  private func saveScreenPreview() {
    // A Quick Connect device isn't saved, so there's no card to show it on.
    guard AppPreferences.shared.showsScreenInWidgets, snapshots.hasFrame, !device.isQuickConnect else { return }
    lastPreviewAt = Date()
    WidgetSync.savePreview(from: snapshots, deviceID: device.id)
  }

  private var activityPhase: SessionPhase {
    if isEnding { return .ended }
    if isInBackground { return .paused }
    if reconnectAttempt > 0, !isConnected { return .reconnecting }
    switch manager.connectionState {
    case .connected: return .live
    case .idle, .authenticating, .connecting: return .connecting
    case .disconnected, .failed: return .failed
    }
  }

  private func makeActivityState() -> KVMConnectionAttributes.ContentState {
    let video = manager.videoState
    return KVMConnectionAttributes.ContentState(
      phase: activityPhase,
      latencyMs: manager.latencyMs,
      resolution: video.hasSignal ? "\(video.width)×\(video.height)" : nil,
      frameRate: video.hasSignal ? Int(video.fps.rounded()) : 0,
      isUltra: preferences.performanceMode == .ultra,
      isObserveOnly: preferences.isObserveOnly,
      reconnectAttempt: reconnectAttempt,
      maxReconnectAttempts: Self.maxReconnectAttempts,
      connectedSince: isConnected || isInBackground ? manager.connectedAt : nil,
      pausedAt: isInBackground ? pausedAt : nil,
      endedAt: isEnding ? Date() : nil
    )
  }

  private static func staleDate(for state: KVMConnectionAttributes.ContentState) -> Date? {
    // A live session sends a heartbeat every minute; if those stop (the app
    // was closed), the activity says it's no longer updating.
    state.phase == .live ? Date().addingTimeInterval(180) : nil
  }

  private func startLiveActivity() {
    guard liveActivity == nil,
          ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    // One session at a time: clear any activity left from an earlier one.
    for activity in Activity<KVMConnectionAttributes>.activities {
      Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
    let attributes = KVMConnectionAttributes(
      deviceName: device.name,
      deviceId: device.id,
      deviceSymbol: device.effectiveSymbol,
      connectionTypeName: device.connectionType.displayName,
      connectionSymbol: device.connectionType.systemImage
    )
    let state = makeActivityState()
    do {
      liveActivity = try Activity.request(
        attributes: attributes,
        content: .init(state: state, staleDate: Self.staleDate(for: state))
      )
      lastActivityState = state
      lastActivityPush = Date()
    } catch {
      // Usually the system's limit on activities; the session works without one.
      manager.log.record(.problem, "Live Activity unavailable: \(error.localizedDescription)")
    }
  }

  /// Pushes the session's state to the Live Activity. Changes that matter
  /// (phase, resolution, mode) go at once; latency only when it moves by a few
  /// milliseconds, and at least once a minute as a heartbeat.
  func updateLiveActivity(force: Bool = false) {
    guard let liveActivity else { return }
    let state = makeActivityState()
    let now = Date()
    if !force, let last = lastActivityState {
      let sincePush = now.timeIntervalSince(lastActivityPush)
      var significant = last
      significant.latencyMs = state.latencyMs
      significant.frameRate = state.frameRate
      let structural = significant != state
      let latencyMoved = abs(last.latencyMs - state.latencyMs) >= 5 && sincePush >= 4
      guard structural || latencyMoved || sincePush >= 60 else { return }
    }
    lastActivityState = state
    lastActivityPush = now
    let content = ActivityContent(state: state, staleDate: Self.staleDate(for: state))
    Task { await liveActivity.update(content) }
  }

  private func endLiveActivity() {
    guard let activity = liveActivity else { return }
    liveActivity = nil
    let state = makeActivityState()
    Task {
      await activity.end(.init(state: state, staleDate: nil), dismissalPolicy: .after(.now + 30))
    }
  }

  var statusMessage: String {
    if reconnectAttempt > 0, !isConnected {
      return "Reconnecting (\(reconnectAttempt)/\(Self.maxReconnectAttempts))"
    }
    switch manager.connectionState {
    case .idle: return "Idle"
    case .authenticating: return "Authenticating"
    case .connecting: return "Connecting"
    case .connected: return preferences.isObserveOnly ? "Observing" : "Connected"
    case .disconnected: return "Disconnected"
    case .failed: return "Connection failed"
    }
  }
}
