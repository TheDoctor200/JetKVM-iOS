import AVFoundation
import UIKit
import WebRTC

/// Draws decoded WebRTC frames through `AVSampleBufferDisplayLayer`.
///
/// This replaces `RTCMTLVideoView`. That view accepted frames and reported them
/// rendered while painting nothing, and because it is a compiled binary there was
/// no way to see why. Everything here is visible and under our control: a frame
/// arrives, it becomes a `CMSampleBuffer`, and it is handed to a layer that is
/// part of the normal UIKit hierarchy.
final class SampleBufferVideoView: UIView, RTCVideoRenderer {
  override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

  private var displayLayer: AVSampleBufferDisplayLayer {
    // Safe by construction: layerClass above guarantees the type.
    layer as! AVSampleBufferDisplayLayer
  }

  /// Reports the first successfully enqueued frame and any failure, so a blank
  /// picture can still be explained from the log.
  var onFirstEnqueue: ((CGSize) -> Void)?
  var onFailure: ((String) -> Void)?
  /// Receives every frame so the screen can be captured on demand.
  var snapshotStore: FrameSnapshotStore?
  /// Ultra Performance: when frames back up, drop the stale ones so the newest
  /// is always what's on screen, trading the odd skipped frame for latency.
  var prefersLowestLatency = false

  private var hasEnqueued = false
  private var reportedFailure = false

  override init(frame: CGRect) {
    super.init(frame: frame)
    setUp()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    setUp()
  }

  private func setUp() {
    backgroundColor = .black
    // The hosting view is already sized to the picture's aspect ratio, so this
    // only guards against a rounding mismatch.
    displayLayer.videoGravity = .resizeAspect
  }

  // MARK: - RTCVideoRenderer

  func setSize(_ size: CGSize) {
    // Sizing is driven by the view hierarchy, not by the frame source.
  }

  func renderFrame(_ frame: RTCVideoFrame?) {
    guard let frame else { return }
    guard let pixelBuffer = Self.pixelBuffer(from: frame) else {
      report("Frame arrived in a pixel format this app could not convert.")
      return
    }
    snapshotStore?.store(pixelBuffer)
    guard let sampleBuffer = Self.sampleBuffer(from: pixelBuffer, timeStampNs: frame.timeStampNs) else {
      report("Frame could not be wrapped for display.")
      return
    }

    // Enqueueing has to happen on the main thread; decode delivers on a worker.
    DispatchQueue.main.async { [weak self] in
      self?.enqueue(sampleBuffer, size: CGSize(width: Int(frame.width), height: Int(frame.height)))
    }
  }

  private func enqueue(_ sampleBuffer: CMSampleBuffer, size: CGSize) {
    let renderer = displayLayer.sampleBufferRenderer
    // A failed renderer stays failed until it is flushed, which is the usual
    // cause of a layer that silently stops updating.
    if renderer.status == .failed {
      renderer.flush()
    } else if prefersLowestLatency, !renderer.isReadyForMoreMediaData {
      renderer.flush()
    }
    renderer.enqueue(sampleBuffer)

    if !hasEnqueued {
      hasEnqueued = true
      onFirstEnqueue?(size)
    }
  }

  private func report(_ message: String) {
    guard !reportedFailure else { return }
    reportedFailure = true
    DispatchQueue.main.async { [weak self] in self?.onFailure?(message) }
  }

  // MARK: - Frame conversion

  /// Hardware H.264 decode hands back a `CVPixelBuffer` directly; anything else
  /// is converted from I420 so no decoder path is left without a picture.
  private static func pixelBuffer(from frame: RTCVideoFrame) -> CVPixelBuffer? {
    if let buffer = frame.buffer as? RTCCVPixelBuffer {
      return buffer.pixelBuffer
    }
    return nv12PixelBuffer(from: frame.buffer.toI420())
  }

  private static func nv12PixelBuffer(from i420: any RTCI420BufferProtocol) -> CVPixelBuffer? {
    let width = Int(i420.width)
    let height = Int(i420.height)
    guard width > 0, height > 0 else { return nil }

    var created: CVPixelBuffer?
    let attributes: [String: Any] = [
      kCVPixelBufferIOSurfacePropertiesKey as String: [:] as CFDictionary
    ]
    guard CVPixelBufferCreate(
      kCFAllocatorDefault,
      width,
      height,
      kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
      attributes as CFDictionary,
      &created
    ) == kCVReturnSuccess, let pixelBuffer = created else { return nil }

    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

    // Luma copies row by row because the source and destination strides differ.
    if let destination = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) {
      let destinationStride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
      let sourceStride = Int(i420.strideY)
      let bytesPerRow = min(destinationStride, sourceStride)
      for row in 0..<height {
        memcpy(
          destination.advanced(by: row * destinationStride),
          i420.dataY.advanced(by: row * sourceStride),
          bytesPerRow
        )
      }
    }

    // Chroma is two separate planes in I420 and interleaved in NV12.
    if let destination = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 1) {
      let destinationStride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 1)
      let chromaWidth = Int(i420.chromaWidth)
      let chromaHeight = Int(i420.chromaHeight)
      let strideU = Int(i420.strideU)
      let strideV = Int(i420.strideV)
      let bytes = destination.assumingMemoryBound(to: UInt8.self)

      for row in 0..<chromaHeight {
        let rowStart = row * destinationStride
        let sourceU = i420.dataU.advanced(by: row * strideU)
        let sourceV = i420.dataV.advanced(by: row * strideV)
        for column in 0..<chromaWidth {
          let offset = rowStart + column * 2
          guard offset + 1 < destinationStride * chromaHeight else { break }
          bytes[offset] = sourceU[column]
          bytes[offset + 1] = sourceV[column]
        }
      }
    }

    return pixelBuffer
  }

  private static func sampleBuffer(
    from pixelBuffer: CVPixelBuffer,
    timeStampNs: Int64
  ) -> CMSampleBuffer? {
    var formatDescription: CMVideoFormatDescription?
    guard CMVideoFormatDescriptionCreateForImageBuffer(
      allocator: kCFAllocatorDefault,
      imageBuffer: pixelBuffer,
      formatDescriptionOut: &formatDescription
    ) == noErr, let formatDescription else { return nil }

    var timing = CMSampleTimingInfo(
      duration: .invalid,
      presentationTimeStamp: CMTime(value: timeStampNs, timescale: 1_000_000_000),
      decodeTimeStamp: .invalid
    )

    var sampleBuffer: CMSampleBuffer?
    guard CMSampleBufferCreateReadyWithImageBuffer(
      allocator: kCFAllocatorDefault,
      imageBuffer: pixelBuffer,
      formatDescription: formatDescription,
      sampleTiming: &timing,
      sampleBufferOut: &sampleBuffer
    ) == noErr, let sampleBuffer else { return nil }

    // Without this the layer waits on the presentation clock, which never runs
    // here because there is no playback timeline — frames would never appear.
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(
      sampleBuffer, createIfNecessary: true
    ), CFArrayGetCount(attachments) > 0 {
      let attachment = unsafeBitCast(
        CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self
      )
      CFDictionarySetValue(
        attachment,
        Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
        Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
      )
    }

    return sampleBuffer
  }
}
