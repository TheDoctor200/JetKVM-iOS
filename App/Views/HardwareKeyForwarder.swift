import UIKit

/// Passes a physical keyboard straight through to the host.
///
/// `UIKey.keyCode` is already a USB HID usage ID, the same numbering the JetKVM's
/// emulated keyboard speaks, so keys map one to one with no layout tables. The
/// full keyboard state (modifiers plus up to six held keys) is resent on every
/// change, which keeps held keys and key repeat behaving like a real keyboard.
final class HardwareKeyForwarder {
  weak var input: WebRTCManager?
  var isEnabled = true {
    didSet { if !isEnabled { releaseAll() } }
  }

  private var heldKeys: [UInt8] = []
  private var modifiers: UInt8 = 0

  private static let firstModifierUsage: UInt8 = 0xE0
  private static let lastModifierUsage: UInt8 = 0xE7

  /// Returns true when the presses were sent to the host, so the caller can skip
  /// UIKit's default handling.
  func handle(_ presses: Set<UIPress>, isDown: Bool) -> Bool {
    guard isEnabled, let input, input.isHIDReady else { return false }
    var handled = false

    for press in presses {
      guard let key = press.key else { continue }
      let usage = key.keyCode.rawValue
      guard usage > 0, usage <= Int(Self.lastModifierUsage) else { continue }
      let code = UInt8(usage)
      handled = true

      if code >= Self.firstModifierUsage {
        let bit: UInt8 = 1 << (code - Self.firstModifierUsage)
        if isDown { modifiers |= bit } else { modifiers &= ~bit }
      } else if isDown {
        if !heldKeys.contains(code) { heldKeys.append(code) }
      } else {
        heldKeys.removeAll { $0 == code }
      }
    }

    guard handled else { return false }
    input.sendKeyboard(
      modifier: HIDService.ModifierKey(rawValue: modifiers),
      keys: Array(heldKeys.suffix(6))
    )
    return true
  }

  /// Lets go of everything, for when focus moves away mid-press and the matching
  /// key-up would otherwise never arrive.
  func releaseAll() {
    guard !heldKeys.isEmpty || modifiers != 0 else { return }
    heldKeys = []
    modifiers = 0
    input?.sendKeyboardRelease()
  }
}
