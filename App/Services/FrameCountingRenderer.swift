import Foundation
import WebRTC

/// Wraps the Metal renderer and counts the frames handed to it.
///
/// WebRTC's own statistics report how many frames the *decoder* produced. They say
/// nothing about whether those frames reached the view. Counting here splits a
/// media problem from a drawing problem, which otherwise look the same: black.
final class FrameCountingRenderer: NSObject, RTCVideoRenderer {
  private let target: RTCVideoRenderer
  private let onFirstFrame: @Sendable (CGSize) -> Void
  private let onCount: @Sendable (Int) -> Void

  private var count = 0
  private var reportedFirstFrame = false
  private let lock = NSLock()

  init(
    target: RTCVideoRenderer,
    onFirstFrame: @escaping @Sendable (CGSize) -> Void,
    onCount: @escaping @Sendable (Int) -> Void
  ) {
    self.target = target
    self.onFirstFrame = onFirstFrame
    self.onCount = onCount
    super.init()
  }

  func setSize(_ size: CGSize) {
    target.setSize(size)
  }

  func renderFrame(_ frame: RTCVideoFrame?) {
    target.renderFrame(frame)
    guard let frame else { return }

    lock.lock()
    count += 1
    let current = count
    let isFirst = !reportedFirstFrame
    if isFirst { reportedFirstFrame = true }
    lock.unlock()

    if isFirst {
      onFirstFrame(CGSize(width: Int(frame.width), height: Int(frame.height)))
    }
    // Reporting every frame would be needless churn; a periodic tick is enough.
    if current % 30 == 0 {
      onCount(current)
    }
  }

  var frameCount: Int {
    lock.lock()
    defer { lock.unlock() }
    return count
  }
}
