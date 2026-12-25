import Foundation

/// Keeps the pointer current on a slow or congested link.
///
/// While the link keeps up, every move goes out the moment it happens. Once a
/// data channel starts to back up, sending more moves only lengthens the queue
/// the computer has to work through, so the pointer trails further and further
/// behind your finger. Instead, moves are held and only the newest is sent once
/// the queue drains: the pointer jumps straight to where your finger is now.
///
/// Button changes are never held. They carry their own position and must
/// arrive in order, so a click or a release always goes out at once.
struct PointerPacer {
  struct Move: Equatable {
    var x: Int32
    var y: Int32
    var buttons: UInt8
  }

  /// Bytes waiting on a channel before moves are held back: about a dozen
  /// 10-byte pointer reports, a frame or two of movement.
  static let backlogLimit: UInt64 = 128

  /// The newest move waiting for the queue to drain.
  private(set) var held: Move?
  /// Moves skipped so far this session, because a newer one replaced them.
  private(set) var skippedCount = 0

  /// Whether `move` should be sent now. When it shouldn't, it's kept as the
  /// newest position, replacing any move held before it.
  mutating func shouldSend(_ move: Move, changesButtons: Bool, backlog: UInt64) -> Bool {
    if changesButtons || backlog <= Self.backlogLimit {
      // Anything sent now is newer than a held move, so that one is stale.
      held = nil
      return true
    }
    if held != nil { skippedCount += 1 }
    held = move
    return false
  }

  /// The held move, once the queue it was waiting on has drained.
  mutating func release(backlog: UInt64) -> Move? {
    guard let move = held, backlog <= Self.backlogLimit else { return nil }
    held = nil
    return move
  }

  mutating func reset() {
    held = nil
    skippedCount = 0
  }
}
