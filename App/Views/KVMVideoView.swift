import SwiftUI
import WebRTC
import UIKit

// UIViewRepresentable wrapping RTCMTLVideoView with a touch overlay for mouse input
struct KVMVideoView: UIViewRepresentable {
  let session: KVMSession
  @Binding var currentButtons: HIDService.MouseButton

  func makeUIView(context: Context) -> KVMTouchView {
    let container = KVMTouchView()
    container.backgroundColor = .black

    let videoView = RTCMTLVideoView(frame: .zero)
    videoView.videoContentMode = .scaleAspectFit
    videoView.translatesAutoresizingMaskIntoConstraints = false
    container.videoView = videoView
    container.addSubview(videoView)

    NSLayoutConstraint.activate([
      videoView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      videoView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      videoView.topAnchor.constraint(equalTo: container.topAnchor),
      videoView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
    ])

    container.onTap = { [weak container] point in
      guard let view = container else { return }
      let norm = view.normalizedPoint(point)
      let x = Int32(norm.x * 32767)
      let y = Int32(norm.y * 32767)
      session.manager.sendPointer(x: x, y: y, buttons: .left)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
        session.manager.sendPointer(x: x, y: y, buttons: [])
      }
    }

    container.onRightTap = { [weak container] point in
      guard let view = container else { return }
      let norm = view.normalizedPoint(point)
      let x = Int32(norm.x * 32767)
      let y = Int32(norm.y * 32767)
      session.manager.sendPointer(x: x, y: y, buttons: .right)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
        session.manager.sendPointer(x: x, y: y, buttons: [])
      }
    }

    container.onMove = { [weak container] point in
      guard let view = container else { return }
      let norm = view.normalizedPoint(point)
      let x = Int32(norm.x * 32767)
      let y = Int32(norm.y * 32767)
      session.manager.sendPointer(x: x, y: y, buttons: [])
    }

    container.onScroll = { deltaY in
      let clamped = Int8(max(-127, min(127, Int(deltaY))))
      session.manager.sendWheel(y: clamped)
    }

    return container
  }

  func updateUIView(_ uiView: KVMTouchView, context: Context) {
    if let track = session.manager.videoTrack {
      track.add(uiView.videoView!)
    }
  }
}

class KVMTouchView: UIView {
  var videoView: RTCMTLVideoView?
  var onTap: ((CGPoint) -> Void)?
  var onRightTap: ((CGPoint) -> Void)?
  var onMove: ((CGPoint) -> Void)?
  var onScroll: ((CGFloat) -> Void)?

  private var lastMoveLocation: CGPoint = .zero

  override init(frame: CGRect) {
    super.init(frame: frame)
    setupGestures()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    setupGestures()
  }

  private func setupGestures() {
    // Single tap: left click
    let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
    tapGesture.numberOfTapsRequired = 1
    tapGesture.numberOfTouchesRequired = 1
    addGestureRecognizer(tapGesture)

    // Two-finger tap: right click
    let rightClickGesture = UITapGestureRecognizer(target: self, action: #selector(handleRightTap(_:)))
    rightClickGesture.numberOfTapsRequired = 1
    rightClickGesture.numberOfTouchesRequired = 2
    addGestureRecognizer(rightClickGesture)

    // Long press: right click (alternative)
    let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
    longPress.minimumPressDuration = 0.5
    longPress.numberOfTouchesRequired = 1
    addGestureRecognizer(longPress)

    // Pan: mouse move
    let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
    panGesture.maximumNumberOfTouches = 1
    addGestureRecognizer(panGesture)

    // Two-finger pan: scroll
    let scrollGesture = UIPanGestureRecognizer(target: self, action: #selector(handleScroll(_:)))
    scrollGesture.minimumNumberOfTouches = 2
    scrollGesture.maximumNumberOfTouches = 2
    addGestureRecognizer(scrollGesture)

    tapGesture.require(toFail: rightClickGesture)
    tapGesture.require(toFail: longPress)
  }

  @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
    onTap?(gesture.location(in: self))
  }

  @objc private func handleRightTap(_ gesture: UITapGestureRecognizer) {
    onRightTap?(gesture.location(in: self))
  }

  @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
    if gesture.state == .began {
      onRightTap?(gesture.location(in: self))
    }
  }

  @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
    let location = gesture.location(in: self)
    if gesture.state == .changed || gesture.state == .began {
      onMove?(location)
    }
  }

  @objc private func handleScroll(_ gesture: UIPanGestureRecognizer) {
    guard gesture.state == .changed else { return }
    let velocity = gesture.velocity(in: self)
    let delta = velocity.y / 500.0
    let clamped = max(-5, min(5, delta))
    onScroll?(-clamped)
    gesture.setTranslation(.zero, in: self)
  }

  func normalizedPoint(_ point: CGPoint) -> CGPoint {
    guard bounds.width > 0, bounds.height > 0 else { return .zero }
    let videoAspect: CGFloat = 16.0 / 9.0
    let viewAspect = bounds.width / bounds.height

    let effectiveWidth: CGFloat
    let effectiveHeight: CGFloat
    let offsetX: CGFloat
    let offsetY: CGFloat

    if viewAspect > videoAspect {
      effectiveHeight = bounds.height
      effectiveWidth = effectiveHeight * videoAspect
      offsetX = (bounds.width - effectiveWidth) / 2
      offsetY = 0
    } else {
      effectiveWidth = bounds.width
      effectiveHeight = effectiveWidth / videoAspect
      offsetX = 0
      offsetY = (bounds.height - effectiveHeight) / 2
    }

    let normalX = max(0, min(1, (point.x - offsetX) / effectiveWidth))
    let normalY = max(0, min(1, (point.y - offsetY) / effectiveHeight))
    return CGPoint(x: normalX, y: normalY)
  }
}
