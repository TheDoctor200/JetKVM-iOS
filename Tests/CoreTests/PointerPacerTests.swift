import Testing
@testable import JetKVMCore

@Suite("Pointer pacing")
struct PointerPacerTests {
  private let busy = PointerPacer.backlogLimit + 1
  private func move(_ x: Int32, buttons: UInt8 = 0) -> PointerPacer.Move {
    .init(x: x, y: 0, buttons: buttons)
  }

  @Test("Moves go straight out while the link keeps up")
  func sendsWhenClear() {
    var pacer = PointerPacer()
    let sent = pacer.shouldSend(move(1), changesButtons: false, backlog: 0)
    #expect(sent)
    #expect(pacer.held == nil)
  }

  @Test("A backed-up link keeps only the newest move")
  func holdsNewest() {
    var pacer = PointerPacer()
    let first = pacer.shouldSend(move(1), changesButtons: false, backlog: busy)
    let second = pacer.shouldSend(move(2), changesButtons: false, backlog: busy)
    #expect(!first && !second)
    #expect(pacer.held == move(2))
    #expect(pacer.skippedCount == 1)

    let stillBusy = pacer.release(backlog: busy)
    #expect(stillBusy == nil)
    let drained = pacer.release(backlog: 0)
    #expect(drained == move(2))
    #expect(pacer.held == nil)
  }

  @Test("Clicks and releases are never held, and replace a held move")
  func buttonChangesGoOut() {
    var pacer = PointerPacer()
    _ = pacer.shouldSend(move(1), changesButtons: false, backlog: busy)
    let press = pacer.shouldSend(move(5, buttons: 1), changesButtons: true, backlog: busy)
    #expect(press)
    #expect(pacer.held == nil)
    let afterDrain = pacer.release(backlog: 0)
    #expect(afterDrain == nil)
  }
}
