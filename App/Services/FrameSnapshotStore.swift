import CoreImage
import CoreVideo
import UIKit

/// Keeps the most recent decoded frame so the remote screen can be captured as a
/// full-resolution screenshot, independent of how it's zoomed or rotated on screen.
///
/// Frames arrive on WebRTC's decode thread and are read on the main thread, so
/// access goes through a lock.
final class FrameSnapshotStore: @unchecked Sendable {
  private let lock = NSLock()
  private var latest: CVPixelBuffer?
  private static let context = CIContext(options: [.cacheIntermediates: false])

  func store(_ pixelBuffer: CVPixelBuffer) {
    lock.lock()
    latest = pixelBuffer
    lock.unlock()
  }

  func clear() {
    lock.lock()
    latest = nil
    lock.unlock()
  }

  var hasFrame: Bool {
    lock.lock()
    defer { lock.unlock() }
    return latest != nil
  }

  /// Renders the latest frame to an image at the remote screen's own resolution.
  func makeImage() -> UIImage? {
    lock.lock()
    let buffer = latest
    lock.unlock()
    guard let buffer else { return nil }

    let image = CIImage(cvPixelBuffer: buffer)
    guard let cgImage = Self.context.createCGImage(image, from: image.extent) else { return nil }
    return UIImage(cgImage: cgImage)
  }

  /// A small JPEG of the latest frame for the home screen widgets, scaled so
  /// its longer side is at most `maxDimension` pixels.
  func makeThumbnailJPEG(maxDimension: CGFloat = 640, quality: CGFloat = 0.6) -> Data? {
    lock.lock()
    let buffer = latest
    lock.unlock()
    guard let buffer else { return nil }

    var image = CIImage(cvPixelBuffer: buffer)
    let longest = max(image.extent.width, image.extent.height)
    guard longest > 0 else { return nil }
    let scale = min(1, maxDimension / longest)
    if scale < 1 {
      image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    }
    guard let cgImage = Self.context.createCGImage(image, from: image.extent.integral) else { return nil }
    return UIImage(cgImage: cgImage).jpegData(compressionQuality: quality)
  }
}
