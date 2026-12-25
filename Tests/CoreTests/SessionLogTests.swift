import Foundation
import Testing
@testable import JetKVMCore

@Suite("Session log")
@MainActor
struct SessionLogTests {
  @Test("Entries record in order with their stage")
  func recordsInOrder() {
    let log = SessionLog()
    log.record(.signaling, "Connecting")
    log.record(.negotiation, "Offer sent")
    #expect(log.entries.count == 2)
    #expect(log.entries[0].stage == .signaling)
    #expect(log.entries[1].message == "Offer sent")
  }

  @Test("The log is capped so a long session does not grow without bound")
  func capsLength() {
    let log = SessionLog()
    for i in 0..<250 {
      log.record(.media, "event \(i)")
    }
    #expect(log.entries.count == 200)
    // The oldest entries are the ones dropped, so the newest survive.
    #expect(log.entries.last?.message == "event 249")
  }

  @Test("Clearing empties the log")
  func clearing() {
    let log = SessionLog()
    log.record(.signaling, "one")
    log.clear()
    #expect(log.entries.isEmpty)
  }

  @Test("The transcript is readable plain text with every entry")
  func transcript() {
    let log = SessionLog()
    log.record(.problem, "Something went wrong")
    #expect(log.transcript.contains("[Problem]"))
    #expect(log.transcript.contains("Something went wrong"))
  }
}
