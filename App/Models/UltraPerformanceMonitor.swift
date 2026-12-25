import Foundation

/// Watches a session running in Ultra Performance and dynamically adapts stream
/// quality and refresh boost so the picture stays crisp and responsive over both
/// constrained mobile data and Wi-Fi without stalling or wasting bandwidth.
///
/// Looks at packet loss deltas between consecutive samples rather than running
/// totals, so an early hiccup never penalizes a link that has since recovered.
struct UltraPerformanceMonitor {
  struct Sample: Equatable {
    var packetsReceived: Int64
    var packetsLost: Int64
    var roundTripMs: Int?
    var link: NetworkLinkCondition
    var adaptToMobileData: Bool
    var isOverheating: Bool
    /// iOS Low Power Mode: the refresh boost pauses to save battery.
    var isLowPowerMode: Bool

    init(
      packetsReceived: Int64,
      packetsLost: Int64,
      roundTripMs: Int? = nil,
      link: NetworkLinkCondition = .wifi,
      adaptToMobileData: Bool = true,
      isOverheating: Bool = false,
      isLowPowerMode: Bool = false
    ) {
      self.packetsReceived = packetsReceived
      self.packetsLost = packetsLost
      self.roundTripMs = roundTripMs
      self.link = link
      self.adaptToMobileData = adaptToMobileData
      self.isOverheating = isOverheating
      self.isLowPowerMode = isLowPowerMode
    }
  }

  enum AdjustmentReason: Equatable {
    case linkChanged(NetworkLinkCondition)
    case networkCongestion
    case linkImproved
    case thermalProtection

    var title: String {
      switch self {
      case .linkChanged(let link):
        return "Tuned for \(link.title)"
      case .networkCongestion:
        return "Link congested"
      case .linkImproved:
        return "Link cleared up"
      case .thermalProtection:
        return "Device is getting warm"
      }
    }

    var systemImage: String {
      switch self {
      case .linkChanged(let link): return link.systemImage
      case .networkCongestion: return "wifi.exclamationmark"
      case .linkImproved: return "sparkles"
      case .thermalProtection: return "thermometer.medium"
      }
    }
  }

  enum Decision: Equatable {
    case setQuality(Double, reason: AdjustmentReason)
    case throttleDisplay(Bool)
  }

  static let lossThreshold = 0.025
  /// Loss this heavy drops quality at once instead of waiting for a streak.
  static let severeLossThreshold = 0.08
  static let cleanLossThreshold = 0.005
  static let highLatencyThresholdMs = 180
  static let cleanLatencyThresholdMs = 110
  static let lossSamplesToStepDown = 3
  static let cleanSamplesToStepUp = 8
  static let heatSamplesToThrottle = 3
  static let minimumPacketsToJudge: Int64 = 15

  static let minimumQuality = 0.35
  static let stepDownDelta = 0.15
  static let severeStepDownDelta = 0.25
  /// After congestion, quality stays below the level that congested for this
  /// many clean samples (about a second each), so it doesn't bounce straight
  /// back into the same trouble.
  static let congestionMemorySamples = 30
  static let stepUpDelta = 0.10
  static let thermalQualityCap = 0.70

  private var previous: Sample?
  private var activeLink: NetworkLinkCondition?
  private(set) var currentQuality: Double = 0.95
  private(set) var isDisplayThrottled = false
  /// Heat, rather than Low Power Mode, is holding quality down.
  private(set) var isThermallyCapped = false
  /// The highest quality allowed while the link recovers from congestion.
  private(set) var congestionCeiling: Double?
  private var congestionMemory = 0
  private(set) var lossyStreak = 0
  private(set) var cleanStreak = 0
  private(set) var heatStreak = 0

  static func initialQuality(for link: NetworkLinkCondition, adaptToMobileData: Bool) -> Double {
    guard adaptToMobileData else { return 0.95 }
    switch link {
    case .lowData: return 0.65
    case .cellular: return 0.75
    case .wifi, .unknown, .offline: return 0.95
    }
  }

  static func ceilingQuality(
    for link: NetworkLinkCondition,
    adaptToMobileData: Bool,
    isThrottled: Bool
  ) -> Double {
    var ceiling: Double
    if adaptToMobileData {
      switch link {
      case .lowData: ceiling = 0.80
      case .cellular: ceiling = 0.90
      case .wifi, .unknown, .offline: ceiling = 1.0
      }
    } else {
      ceiling = 1.0
    }
    if isThrottled {
      ceiling = min(ceiling, thermalQualityCap)
    }
    return ceiling
  }

  mutating func prime(link: NetworkLinkCondition, adaptToMobileData: Bool) -> Double {
    let initial = Self.initialQuality(for: link, adaptToMobileData: adaptToMobileData)
    activeLink = link
    currentQuality = initial
    lossyStreak = 0
    cleanStreak = 0
    return initial
  }

  /// Records one statistics sample and returns any quality or display adjustments.
  mutating func record(_ sample: Sample) -> [Decision] {
    defer { previous = sample }
    var decisions: [Decision] = []

    // 1. Thermal protection: pause the 120 Hz boost & cap bitrate if the phone
    //    gets hot. Low Power Mode pauses the boost too, but leaves quality alone.
    heatStreak = sample.isOverheating ? heatStreak + 1 : 0
    let isHot = heatStreak >= Self.heatSamplesToThrottle
    let shouldThrottle = isHot || sample.isLowPowerMode
    if shouldThrottle != isDisplayThrottled {
      isDisplayThrottled = shouldThrottle
      decisions.append(.throttleDisplay(shouldThrottle))
    }
    if isHot != isThermallyCapped {
      isThermallyCapped = isHot
      if isHot && currentQuality > Self.thermalQualityCap {
        currentQuality = Self.thermalQualityCap
        decisions.append(.setQuality(currentQuality, reason: .thermalProtection))
      }
    }

    // 2. Network interface change (e.g. Wi-Fi <-> Mobile Data / Low Data Mode).
    if let prevLink = activeLink, prevLink != sample.link, sample.link != .offline {
      activeLink = sample.link
      let retargeted = Self.initialQuality(for: sample.link, adaptToMobileData: sample.adaptToMobileData)
      let capped = min(retargeted, Self.ceilingQuality(
        for: sample.link,
        adaptToMobileData: sample.adaptToMobileData,
        isThrottled: isThermallyCapped
      ))
      lossyStreak = 0
      cleanStreak = 0
      // A different network gets a fresh start.
      congestionCeiling = nil
      congestionMemory = 0
      if abs(capped - currentQuality) >= 0.05 {
        currentQuality = capped
        decisions.append(.setQuality(capped, reason: .linkChanged(sample.link)))
        return decisions
      }
    } else if activeLink == nil {
      activeLink = sample.link
    }

    guard let previous,
          sample.packetsReceived >= previous.packetsReceived,
          sample.packetsLost >= previous.packetsLost else {
      lossyStreak = 0
      return decisions
    }

    let received = sample.packetsReceived - previous.packetsReceived
    let lost = sample.packetsLost - previous.packetsLost
    let total = received + lost
    guard total >= Self.minimumPacketsToJudge else {
      // A still screen sends very little; don't treat idle traffic as congestion.
      return decisions
    }

    let lossRatio = Double(lost) / Double(total)
    let isHighLatency = (sample.roundTripMs ?? 0) > Self.highLatencyThresholdMs
    let isStrained = lossRatio > Self.lossThreshold || isHighLatency
    let isSevere = lossRatio > Self.severeLossThreshold

    if isStrained {
      cleanStreak = 0
      lossyStreak += 1
      if isSevere || lossyStreak >= Self.lossSamplesToStepDown {
        lossyStreak = 0
        let delta = isSevere ? Self.severeStepDownDelta : Self.stepDownDelta
        let lowered = max(Self.minimumQuality, (currentQuality - delta).rounded(to: 0.05))
        if lowered < currentQuality - 0.01 {
          // Remember where the trouble started, a notch below it.
          let remembered = max(Self.minimumQuality, (currentQuality - 0.05).rounded(to: 0.05))
          congestionCeiling = min(congestionCeiling ?? remembered, remembered)
          congestionMemory = Self.congestionMemorySamples
          currentQuality = lowered
          decisions.append(.setQuality(lowered, reason: .networkCongestion))
        }
      }
    } else {
      lossyStreak = 0
      let isClean = lossRatio <= Self.cleanLossThreshold
        && (sample.roundTripMs ?? 0) <= Self.cleanLatencyThresholdMs
      if isClean {
        cleanStreak += 1
        if congestionMemory > 0 {
          congestionMemory -= 1
          if congestionMemory == 0 { congestionCeiling = nil }
        }
        if cleanStreak >= Self.cleanSamplesToStepUp {
          cleanStreak = 0
          let ceiling = min(
            Self.ceilingQuality(
              for: sample.link,
              adaptToMobileData: sample.adaptToMobileData,
              isThrottled: isThermallyCapped
            ),
            congestionCeiling ?? 1
          )
          let raised = min(ceiling, (currentQuality + Self.stepUpDelta).rounded(to: 0.05))
          if raised > currentQuality + 0.01 {
            currentQuality = raised
            decisions.append(.setQuality(raised, reason: .linkImproved))
          }
        }
      } else {
        cleanStreak = 0
      }
    }

    return decisions
  }

  mutating func reset() {
    self = UltraPerformanceMonitor()
  }
}

private extension Double {
  func rounded(to step: Double) -> Double {
    let stepped = (self / step).rounded() * step
    return (stepped * 100).rounded() / 100
  }
}
