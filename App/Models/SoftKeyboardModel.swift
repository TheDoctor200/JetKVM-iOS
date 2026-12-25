import Foundation

/// State behind the live on-screen keyboard: typed characters go straight to the
/// host as they're typed, and the accessory bar adds the keys iOS doesn't have
/// (Esc, Tab, arrows, function keys) plus one-shot modifiers.
@Observable
final class SoftKeyboardModel {
  /// Modifiers latched from the accessory bar. They apply to the next key and
  /// then clear, like Sticky Keys.
  private(set) var stickyModifiers: HIDService.ModifierKey = []

  @ObservationIgnored weak var session: KVMSession?
  @ObservationIgnored var onDismiss: () -> Void = {}
  @ObservationIgnored var onOpenKeyPanel: () -> Void = {}

  var hostPlatform: HostPlatform {
    session?.preferences.hostPlatform ?? .windows
  }

  func isLatched(_ modifier: HIDService.ModifierKey) -> Bool {
    stickyModifiers.contains(modifier)
  }

  func toggle(_ modifier: HIDService.ModifierKey) {
    if stickyModifiers.contains(modifier) {
      stickyModifiers.remove(modifier)
    } else {
      stickyModifiers.insert(modifier)
    }
  }

  /// Text from the system keyboard. A single character combines with any latched
  /// modifiers (so Ctrl then C sends Ctrl+C); longer insertions, such as
  /// dictation or a QuickType suggestion, are typed out as-is.
  func insert(_ text: String) {
    guard let session else { return }
    if text.count == 1, !stickyModifiers.isEmpty, let character = text.first,
       let keystroke = session.keystrokes(for: character)?.first {
      session.press(keystroke.key, modifier: keystroke.modifier.union(consumeModifiers()))
      return
    }
    session.type(text)
  }

  func deleteBackward() {
    session?.press(.backspace, modifier: consumeModifiers())
  }

  func press(_ key: HIDKeyCode) {
    session?.press(key, modifier: consumeModifiers())
  }

  func typeClipboard() {
    session?.typeClipboard()
  }

  private func consumeModifiers() -> HIDService.ModifierKey {
    let modifiers = stickyModifiers
    stickyModifiers = []
    return modifiers
  }
}
