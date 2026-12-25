import SwiftUI
import UIKit

/// An invisible text-input target that brings up the system keyboard and sends
/// every keystroke to the host as it's typed, instead of collecting a draft.
///
/// Autocorrect, smart punctuation, and capitalization are all off so what reaches
/// the host is exactly what was typed.
final class SoftKeyboardInputView: UIView, UIKeyInput {
  let model = SoftKeyboardModel()
  var forwarder: HardwareKeyForwarder?
  var onFocusChange: ((Bool) -> Void)?

  private lazy var accessory: UIInputView = {
    let container = UIInputView(
      // The system stretches an accessory view to the keyboard's width.
      frame: CGRect(x: 0, y: 0, width: 320, height: 50),
      inputViewStyle: .keyboard
    )
    container.allowsSelfSizing = true
    let host = UIHostingController(rootView: KeyboardAccessoryBar(model: model))
    host.view.backgroundColor = .clear
    host.view.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(host.view)
    NSLayoutConstraint.activate([
      host.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      host.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      host.view.topAnchor.constraint(equalTo: container.topAnchor),
      host.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
      host.view.heightAnchor.constraint(equalToConstant: 50)
    ])
    accessoryHost = host
    return container
  }()
  private var accessoryHost: UIHostingController<KeyboardAccessoryBar>?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = false
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
  }

  override var canBecomeFirstResponder: Bool { true }

  override var inputAccessoryView: UIView? { accessory }

  override func tintColorDidChange() {
    super.tintColorDidChange()
    accessory.tintColor = tintColor
  }

  @discardableResult
  override func becomeFirstResponder() -> Bool {
    let became = super.becomeFirstResponder()
    if became { onFocusChange?(true) }
    return became
  }

  @discardableResult
  override func resignFirstResponder() -> Bool {
    let resigned = super.resignFirstResponder()
    if resigned {
      forwarder?.releaseAll()
      onFocusChange?(false)
    }
    return resigned
  }

  // MARK: - UIKeyInput

  /// Always true so the delete key keeps firing even though nothing is stored here.
  var hasText: Bool { true }

  func insertText(_ text: String) {
    model.insert(text)
  }

  func deleteBackward() {
    model.deleteBackward()
  }

  // MARK: - UITextInputTraits

  var autocorrectionType: UITextAutocorrectionType = .no
  var autocapitalizationType: UITextAutocapitalizationType = .none
  var spellCheckingType: UITextSpellCheckingType = .no
  var smartQuotesType: UITextSmartQuotesType = .no
  var smartDashesType: UITextSmartDashesType = .no
  var smartInsertDeleteType: UITextSmartInsertDeleteType = .no
  var keyboardType: UIKeyboardType = .asciiCapable
  var keyboardAppearance: UIKeyboardAppearance = .dark
  var returnKeyType: UIReturnKeyType = .default

  // MARK: - Hardware keys

  // A connected keyboard sends presses here while this view has focus. Handing
  // them to the forwarder keeps exact key codes (and held keys) instead of the
  // characters UIKeyInput would turn them into.

  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if forwarder?.handle(presses, isDown: true) != true {
      super.pressesBegan(presses, with: event)
    }
  }

  override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if forwarder?.handle(presses, isDown: false) != true {
      super.pressesEnded(presses, with: event)
    }
  }

  override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if forwarder?.handle(presses, isDown: false) != true {
      super.pressesCancelled(presses, with: event)
    }
  }
}
