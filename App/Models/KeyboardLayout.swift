import Foundation

/// The keyboard layout the computer behind the JetKVM uses.
///
/// The emulated keyboard sends key *positions* (HID usage codes), and the
/// computer turns those into characters with its own layout. Typing text
/// therefore has to pick the keys that produce each character on that layout:
/// on German QWERTZ, "z" is where US has "y", "@" needs AltGr+Q, and so on.
/// The layout comes from the JetKVM's own setting, the same one its web
/// interface uses.
enum KeyboardLayout: String, CaseIterable, Identifiable, Codable {
  case usEnglish
  case german

  var id: String { rawValue }

  var title: String {
    switch self {
    case .usEnglish: return "English (US)"
    case .german: return "German"
    }
  }

  /// Maps the firmware's layout code, such as "en-US" or "de-DE".
  init(deviceCode: String) {
    let code = deviceCode.lowercased()
    if code.hasPrefix("de") {
      self = .german
    } else {
      self = .usEnglish
    }
  }

  /// One key press: a key plus the modifiers held with it.
  struct Keystroke: Equatable {
    var key: HIDKeyCode
    var modifier: HIDService.ModifierKey = []
  }

  /// The key presses that type `character` on this layout, or nil when the
  /// layout has no key for it. Dead keys (^ ´ `) need a press of the accent
  /// followed by Space, so some characters take two keystrokes.
  func keystrokes(for character: Character, on platform: HostPlatform = .windows) -> [Keystroke]? {
    switch self {
    case .usEnglish:
      let (key, modifier) = HIDKeyCode.from(character: character)
      return key.map { [Keystroke(key: $0, modifier: modifier)] }
    case .german:
      return Self.german(character, platform: platform)
    }
  }

  /// Whether this layout can type the character at all.
  func canType(_ character: Character) -> Bool {
    keystrokes(for: character) != nil
  }

  // MARK: - German (QWERTZ, ISO)

  private static func german(_ character: Character, platform: HostPlatform) -> [Keystroke]? {
    // Letters: QWERTZ swaps Y and Z; everything else sits where US has it.
    if let lower = character.lowercased().first, lower.isASCII, lower.isLetter {
      let swapped: Character = lower == "y" ? "z" : (lower == "z" ? "y" : lower)
      guard let key = HIDKeyCode.from(character: swapped).key else { return nil }
      return [Keystroke(key: key, modifier: character.isUppercase ? .leftShift : [])]
    }

    // Characters typed with AltGr on Windows and Linux, or Option on a Mac.
    if let altGr = (platform == .mac ? germanMacOption : germanAltGr)[character] {
      return [altGr]
    }

    if let key = germanUnshifted[character] { return [Keystroke(key: key)] }
    if let key = germanShifted[character] { return [Keystroke(key: key, modifier: .leftShift)] }

    switch character {
    case "^": return [Keystroke(key: .grave), Keystroke(key: .space)]
    case "´": return [Keystroke(key: .equal), Keystroke(key: .space)]
    case "`": return [Keystroke(key: .equal, modifier: .leftShift), Keystroke(key: .space)]
    default: return nil
    }
  }

  private static let germanUnshifted: [Character: HIDKeyCode] = [
    "1": .num1, "2": .num2, "3": .num3, "4": .num4, "5": .num5,
    "6": .num6, "7": .num7, "8": .num8, "9": .num9, "0": .num0,
    " ": .space, "\n": .enter, "\r": .enter, "\t": .tab,
    "ß": .minus, "ü": .leftBracket, "+": .rightBracket, "#": .nonUSHash,
    "ö": .semicolon, "ä": .quote, ",": .comma, ".": .period, "-": .slash,
    "<": .nonUSBackslash
  ]

  private static let germanShifted: [Character: HIDKeyCode] = [
    "!": .num1, "\"": .num2, "§": .num3, "$": .num4, "%": .num5,
    "&": .num6, "/": .num7, "(": .num8, ")": .num9, "=": .num0,
    "?": .minus, "Ü": .leftBracket, "*": .rightBracket, "'": .nonUSHash,
    "Ö": .semicolon, "Ä": .quote, "°": .grave, ";": .comma, ":": .period,
    "_": .slash, ">": .nonUSBackslash
  ]

  /// AltGr is the right Alt key on Windows and Linux.
  private static let germanAltGr: [Character: Keystroke] = [
    "@": Keystroke(key: .q, modifier: .rightAlt),
    "€": Keystroke(key: .e, modifier: .rightAlt),
    "{": Keystroke(key: .num7, modifier: .rightAlt),
    "[": Keystroke(key: .num8, modifier: .rightAlt),
    "]": Keystroke(key: .num9, modifier: .rightAlt),
    "}": Keystroke(key: .num0, modifier: .rightAlt),
    "\\": Keystroke(key: .minus, modifier: .rightAlt),
    "~": Keystroke(key: .rightBracket, modifier: .rightAlt),
    "|": Keystroke(key: .nonUSBackslash, modifier: .rightAlt),
    "²": Keystroke(key: .num2, modifier: .rightAlt),
    "³": Keystroke(key: .num3, modifier: .rightAlt),
    "µ": Keystroke(key: .m, modifier: .rightAlt)
  ]

  /// The German Mac layout reaches the same characters with Option.
  private static let germanMacOption: [Character: Keystroke] = [
    "@": Keystroke(key: .l, modifier: .leftAlt),
    "€": Keystroke(key: .e, modifier: .leftAlt),
    "[": Keystroke(key: .num5, modifier: .leftAlt),
    "]": Keystroke(key: .num6, modifier: .leftAlt),
    "{": Keystroke(key: .num8, modifier: .leftAlt),
    "}": Keystroke(key: .num9, modifier: .leftAlt),
    "|": Keystroke(key: .num7, modifier: .leftAlt),
    "\\": Keystroke(key: .num7, modifier: [.leftAlt, .leftShift]),
    "~": Keystroke(key: .n, modifier: .leftAlt)
  ]
}
