import UIKit

/// Lets SwiftUI controls reach into the UIKit screen view for actions that aren't
/// state, such as zooming one step or raising the keyboard.
final class KVMScreenController {
  weak var view: KVMScreenView?

  func zoomIn() { view?.zoom(by: 1.5) }
  func zoomOut() { view?.zoom(by: 1 / 1.5) }
  func resetZoom() { view?.resetFraming() }

  func setKeyboardVisible(_ visible: Bool) {
    view?.setSoftKeyboardVisible(visible)
  }
}
