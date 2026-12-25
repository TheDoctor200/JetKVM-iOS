import Foundation

/// Runs Ultra Performance for one session: picks an optimal stream quality for
/// the active link (Wi-Fi, mobile data, or Low Data Mode), enables newest-frame
/// low-latency delivery, and adapts bitrate dynamically to stay smooth.
@Observable
final class PerformanceController {
  enum Status: Equatable {
    /// Standard mode, leaving the device's saved quality untouched.
    case standard
    /// Performance Mode was selected and is negotiating with the device.
    case starting
    /// Performance Mode is actively managing stream quality for the current link.
    case active(quality: Double, link: NetworkLinkCondition)
    /// Performance Mode could not apply changes on this device.
    case unavailable(String)
  }

  private(set) var status: Status = .standard
  /// The refresh boost is paused, because the phone is warm or in Low Power Mode.
  private(set) var isThermallyThrottled = false

  /// True while the renderer should flush stale frames immediately so the newest
  /// frame is always shown first.
  var prefersLowestLatency: Bool {
    switch status {
    case .starting, .active: return true
    case .standard, .unavailable: return false
    }
  }

  /// True while the phone should drive 120 Hz ProMotion for smooth panning and cursor motion.
  var isBoosting: Bool {
    prefersLowestLatency && AppPreferences.shared.proMotionBoost && !isThermallyThrottled
  }

  var linkCondition: NetworkLinkCondition {
    linkMonitor.current
  }

  var activeQualityFactor: Double? {
    if case .active(let quality, _) = status { return quality }
    return nil
  }

  @ObservationIgnored private let manager: WebRTCManager
  @ObservationIgnored private let preferences: ViewerPreferences
  @ObservationIgnored private let toasts: SessionToastCenter
  @ObservationIgnored private let linkMonitor = NetworkLinkMonitor()
  @ObservationIgnored private var monitor = UltraPerformanceMonitor()
  /// The device's quality before Performance Mode touched it, restored when returning to Standard.
  @ObservationIgnored private var standardQuality: Double?
  @ObservationIgnored private var applyTask: Task<Void, Never>?
  @ObservationIgnored private var lastQualityPushAt: Date = .distantPast

  init(manager: WebRTCManager, preferences: ViewerPreferences, toasts: SessionToastCenter) {
    self.manager = manager
    self.preferences = preferences
    self.toasts = toasts
  }

  var mode: StreamPerformanceMode { preferences.performanceMode }

  // MARK: - Session events

  func connectionDidBecomeReady() {
    guard mode == .ultra else {
      status = .standard
      return
    }
    engage()
  }

  func connectionDidEnd() {
    applyTask?.cancel()
    monitor.reset()
    isThermallyThrottled = false
    if status != .standard, mode == .ultra { status = .starting }
  }

  /// Feeds a statistics sample to the adaptive monitor.
  func record(_ diagnostics: ConnectionDiagnostics) {
    guard case .active = status else { return }
    let thermal = ProcessInfo.processInfo.thermalState
    let sample = UltraPerformanceMonitor.Sample(
      packetsReceived: diagnostics.packetsReceived,
      packetsLost: diagnostics.packetsLost,
      roundTripMs: diagnostics.roundTripMs,
      link: linkMonitor.current,
      adaptToMobileData: AppPreferences.shared.adaptToMobileData,
      isOverheating: thermal == .serious || thermal == .critical,
      isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
    )
    let decisions = monitor.record(sample)
    for decision in decisions {
      switch decision {
      case .throttleDisplay(let throttled):
        isThermallyThrottled = throttled
      case .setQuality(let target, let reason):
        applyAdaptiveQuality(target, reason: reason)
      }
    }
  }

  // MARK: - Choosing a mode

  func setMode(_ newMode: StreamPerformanceMode) {
    guard newMode != mode || status.isUnavailable else { return }
    preferences.performanceMode = newMode
    switch newMode {
    case .ultra: engage()
    case .standard: disengage()
    }
  }

  func retry() {
    guard mode == .ultra else { return }
    toasts.show("Retrying Ultra Performance", systemImage: "arrow.clockwise", duration: .seconds(1.5))
    engage()
  }

  // MARK: - Applying

  private func engage() {
    applyTask?.cancel()
    monitor.reset()
    isThermallyThrottled = false
    status = .starting

    let link = linkMonitor.current
    let initialTarget = monitor.prime(
      link: link,
      adaptToMobileData: AppPreferences.shared.adaptToMobileData
    )
    let manager = manager

    applyTask = Task { @MainActor [weak self] in
      for _ in 0..<20 where !manager.rpc.isReady {
        try? await Task.sleep(for: .milliseconds(500))
        if Task.isCancelled { return }
      }
      guard let self, !Task.isCancelled else { return }
      guard manager.rpc.isReady else {
        self.status = .unavailable("Device didn't respond on the control channel.")
        return
      }

      if self.standardQuality == nil {
        self.standardQuality = try? await manager.rpc.getStreamQualityFactor()
      }

      do {
        try await manager.rpc.setStreamQualityFactor(initialTarget)
        guard !Task.isCancelled else { return }
        self.lastQualityPushAt = Date()
        self.status = .active(quality: initialTarget, link: link)
        let pct = Int((initialTarget * 100).rounded())
        self.manager.log.record(.media, "Ultra Performance active (\(link.title), \(pct)% quality)")
        self.toasts.show(
          "Ultra Performance on",
          detail: "\(link.title) · \(pct)% crisp adaptive stream",
          systemImage: link.systemImage,
          style: .success
        )
      } catch {
        self.status = .unavailable("The device declined the quality update.")
        self.toasts.show(
          "Ultra Performance unavailable",
          detail: error.localizedDescription,
          systemImage: "bolt.horizontal",
          style: .warning
        )
      }
    }
  }

  private func disengage() {
    applyTask?.cancel()
    monitor.reset()
    isThermallyThrottled = false
    status = .standard
    restoreStandardQuality()
    toasts.show(
      "Standard mode",
      detail: StreamPerformanceMode.standard.detail,
      systemImage: StreamPerformanceMode.standard.systemImage
    )
  }

  private func applyAdaptiveQuality(_ target: Double, reason: UltraPerformanceMonitor.AdjustmentReason) {
    let now = Date()
    // Allow immediate reductions during congestion; avoid chattering upward too rapidly.
    if case .linkImproved = reason, now.timeIntervalSince(lastQualityPushAt) < 4 {
      return
    }
    lastQualityPushAt = now
    let link = linkMonitor.current
    status = .active(quality: target, link: link)
    let pct = Int((target * 100).rounded())
    manager.log.record(.media, "Ultra Performance: \(reason.title) → \(pct)%")

    let manager = manager
    Task {
      guard manager.rpc.isReady else { return }
      try? await manager.rpc.setStreamQualityFactor(target)
    }

    switch reason {
    case .linkChanged, .thermalProtection:
      toasts.show(
        reason.title,
        detail: "Stream quality tuned to \(pct)%",
        systemImage: reason.systemImage,
        style: .neutral,
        duration: .seconds(2.2)
      )
    case .networkCongestion:
      toasts.show(
        "Adapting to link",
        detail: "Quality at \(pct)% to keep video smooth",
        systemImage: reason.systemImage,
        style: .warning,
        duration: .seconds(2.2)
      )
    case .linkImproved:
      break
    }
  }

  private func restoreStandardQuality() {
    guard let quality = standardQuality else { return }
    let manager = manager
    Task {
      guard manager.rpc.isReady else { return }
      try? await manager.rpc.setStreamQualityFactor(quality)
    }
  }
}

extension PerformanceController.Status {
  var isActive: Bool {
    if case .active = self { return true }
    return false
  }

  var isUnavailable: Bool {
    if case .unavailable = self { return true }
    return false
  }

  var unavailableMessage: String? {
    if case .unavailable(let message) = self { return message }
    return nil
  }
}
