import CoreGraphics

/// The coordinate space the floating controls are laid out in.
///
/// When the remote picture is turned a quarter turn so a phone can be held
/// sideways (with rotation lock on), the controls turn with it so they read the
/// right way up in your hands. This maps between the device's own screen space
/// and that turned space, which has the same rotation as the picture.
struct ControlSpace: Equatable {
  /// Size of the view in the device's own orientation.
  var screenSize: CGSize
  var rotation: ScreenRotation

  /// Size of the turned space the controls lay out in.
  var size: CGSize {
    rotation.swapsAxes
      ? CGSize(width: screenSize.height, height: screenSize.width)
      : screenSize
  }

  /// Converts a point in screen space into control space.
  ///
  /// A quarter turn clockwise puts the controls' top edge along the screen's
  /// right edge and their left edge along the screen's top.
  func controlPoint(for point: CGPoint) -> CGPoint {
    let width = screenSize.width
    let height = screenSize.height
    switch rotation {
    case .none:
      return point
    case .quarter:
      return CGPoint(x: point.y, y: width - point.x)
    case .half:
      return CGPoint(x: width - point.x, y: height - point.y)
    case .threeQuarter:
      return CGPoint(x: height - point.y, y: point.x)
    }
  }

  /// The screen's safe-area insets, expressed along the turned edges.
  func controlInsets(_ insets: EdgeInsetValues) -> EdgeInsetValues {
    switch rotation {
    case .none:
      return insets
    case .quarter:
      return EdgeInsetValues(top: insets.trailing, leading: insets.top, bottom: insets.leading, trailing: insets.bottom)
    case .half:
      return EdgeInsetValues(top: insets.bottom, leading: insets.trailing, bottom: insets.top, trailing: insets.leading)
    case .threeQuarter:
      return EdgeInsetValues(top: insets.leading, leading: insets.bottom, bottom: insets.trailing, trailing: insets.top)
    }
  }

  /// Which horizontal band of the control space a point falls in, so the control
  /// bar can move to the other edge when the cursor comes near it.
  func band(for screenPoint: CGPoint, bandHeight: CGFloat) -> CursorBand {
    let point = controlPoint(for: screenPoint)
    let height = size.height
    guard height > bandHeight * 2 else { return .middle }
    if point.y < bandHeight { return .top }
    if point.y > height - bandHeight { return .bottom }
    return .middle
  }
}

/// Edge insets without depending on SwiftUI or UIKit, so the mapping stays
/// testable on its own.
struct EdgeInsetValues: Equatable {
  var top: CGFloat = 0
  var leading: CGFloat = 0
  var bottom: CGFloat = 0
  var trailing: CGFloat = 0
}

/// Where the remote cursor is, relative to the edges the control bar can sit on.
enum CursorBand: Equatable {
  case top
  case middle
  case bottom
}
