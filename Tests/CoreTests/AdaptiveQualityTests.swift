import Foundation
import Testing
@testable import JetKVMCore

@Suite("Adaptive quality")
struct AdaptiveQualityTests {
  /// Feeds windows of 100 received packets with `lost` extra lost packets each.
  private func feed(
    _ monitor: inout UltraPerformanceMonitor,
    windows: Int,
    lostPerWindow: Int64,
    start: inout (received: Int64, lost: Int64),
    link: NetworkLinkCondition = .wifi,
    lowPower: Bool = false
  ) -> [UltraPerformanceMonitor.Decision] {
    var decisions: [UltraPerformanceMonitor.Decision] = []
    for _ in 0..<windows {
      start.received += 100
      start.lost += lostPerWindow
      decisions += monitor.record(.init(
        packetsReceived: start.received,
        packetsLost: start.lost,
        roundTripMs: 30,
        link: link,
        isLowPowerMode: lowPower
      ))
    }
    return decisions
  }

  @Test("Heavy loss drops quality at once")
  func severeLossDropsImmediately() {
    var monitor = UltraPerformanceMonitor()
    _ = monitor.prime(link: .wifi, adaptToMobileData: true)
    var counters: (received: Int64, lost: Int64) = (0, 0)
    _ = feed(&monitor, windows: 1, lostPerWindow: 0, start: &counters)
    let decisions = feed(&monitor, windows: 1, lostPerWindow: 15, start: &counters)
    #expect(decisions == [.setQuality(0.70, reason: .networkCongestion)])
  }

  @Test("After congestion, quality stays below the level that congested for a while")
  func congestionMemoryPreventsBouncing() {
    var monitor = UltraPerformanceMonitor()
    _ = monitor.prime(link: .wifi, adaptToMobileData: true)
    var counters: (received: Int64, lost: Int64) = (0, 0)
    _ = feed(&monitor, windows: 1, lostPerWindow: 0, start: &counters)
    _ = feed(&monitor, windows: 1, lostPerWindow: 15, start: &counters)
    #expect(monitor.currentQuality == 0.70)
    #expect(monitor.congestionCeiling == 0.90)

    // Clean link: climbs back, but stops short of the 95% that congested.
    _ = feed(&monitor, windows: 24, lostPerWindow: 0, start: &counters)
    #expect(monitor.currentQuality == 0.90)

    // Once the memory runs out, it may try the top again.
    _ = feed(&monitor, windows: 16, lostPerWindow: 0, start: &counters)
    #expect(monitor.congestionCeiling == nil)
    #expect(monitor.currentQuality == 1.0)
  }

  @Test("Low Power Mode pauses the refresh boost without lowering quality")
  func lowPowerPausesBoostOnly() {
    var monitor = UltraPerformanceMonitor()
    _ = monitor.prime(link: .wifi, adaptToMobileData: true)
    var counters: (received: Int64, lost: Int64) = (0, 0)
    let on = feed(&monitor, windows: 1, lostPerWindow: 0, start: &counters, lowPower: true)
    #expect(on == [.throttleDisplay(true)])
    #expect(monitor.currentQuality == 0.95)
    let off = feed(&monitor, windows: 1, lostPerWindow: 0, start: &counters, lowPower: false)
    #expect(off == [.throttleDisplay(false)])
  }

  @Test("Switching networks clears the congestion memory")
  func networkChangeResetsMemory() {
    var monitor = UltraPerformanceMonitor()
    _ = monitor.prime(link: .wifi, adaptToMobileData: true)
    var counters: (received: Int64, lost: Int64) = (0, 0)
    _ = feed(&monitor, windows: 1, lostPerWindow: 0, start: &counters)
    _ = feed(&monitor, windows: 1, lostPerWindow: 15, start: &counters)
    #expect(monitor.congestionCeiling != nil)
    _ = feed(&monitor, windows: 1, lostPerWindow: 0, start: &counters, link: .cellular)
    #expect(monitor.congestionCeiling == nil)
    #expect(monitor.currentQuality == 0.75)
  }
}
