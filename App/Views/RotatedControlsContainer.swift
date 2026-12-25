import SwiftUI

/// Lays its content out in the picture's rotation, so a phone held sideways
/// (with rotation lock on) gets controls that read the right way up.
///
/// The content is given the turned size and the safe-area insets mapped onto
/// the turned edges, and is expected to apply those insets itself, since the
/// system's safe area doesn't follow a rotation effect.
struct RotatedControlsContainer<Content: View>: View {
  var rotation: ScreenRotation
  /// The device's safe-area insets, read by a parent that respects the safe area.
  var safeAreaInsets: EdgeInsets
  @ViewBuilder var content: (_ size: CGSize, _ insets: EdgeInsets) -> Content

  var body: some View {
    GeometryReader { proxy in
      let space = ControlSpace(screenSize: proxy.size, rotation: rotation)
      let mapped = space.controlInsets(EdgeInsetValues(
        top: safeAreaInsets.top,
        leading: safeAreaInsets.leading,
        bottom: safeAreaInsets.bottom,
        trailing: safeAreaInsets.trailing
      ))

      content(
        space.size,
        EdgeInsets(top: mapped.top, leading: mapped.leading, bottom: mapped.bottom, trailing: mapped.trailing)
      )
      .frame(width: space.size.width, height: space.size.height)
      .rotationEffect(.degrees(Double(rotation.rawValue)))
      .frame(width: proxy.size.width, height: proxy.size.height)
    }
    .ignoresSafeArea()
  }
}
