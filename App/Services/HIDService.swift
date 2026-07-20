import Foundation

// Binary HID protocol for JetKVM
// Protocol version 1
struct HIDService {
  static let protocolVersion: UInt8 = 0x01

  enum MessageType: UInt8 {
    case handshake = 0x01
    case keyboardReport = 0x02
    case pointerReport = 0x03
    case wheelReport = 0x04
    case keypressReport = 0x05
    case mouseReport = 0x06
  }

  struct ModifierKey: OptionSet {
    var rawValue: UInt8
    static let leftCtrl   = ModifierKey(rawValue: 1 << 0)
    static let leftShift  = ModifierKey(rawValue: 1 << 1)
    static let leftAlt    = ModifierKey(rawValue: 1 << 2)
    static let leftMeta   = ModifierKey(rawValue: 1 << 3)
    static let rightCtrl  = ModifierKey(rawValue: 1 << 4)
    static let rightShift = ModifierKey(rawValue: 1 << 5)
    static let rightAlt   = ModifierKey(rawValue: 1 << 6)
    static let rightMeta  = ModifierKey(rawValue: 1 << 7)
  }

  struct MouseButton: OptionSet {
    var rawValue: UInt8
    static let left   = MouseButton(rawValue: 1 << 0)
    static let right  = MouseButton(rawValue: 1 << 1)
    static let middle = MouseButton(rawValue: 1 << 2)
  }

  static func handshake() -> Data {
    Data([MessageType.handshake.rawValue, protocolVersion])
  }

  // Absolute pointer: x, y in 0...32767
  static func pointerReport(x: Int32, y: Int32, buttons: MouseButton) -> Data {
    var data = Data(count: 10)
    data[0] = MessageType.pointerReport.rawValue
    withUnsafeBytes(of: x.littleEndian) { bytes in
      data[1] = bytes[0]; data[2] = bytes[1]; data[3] = bytes[2]; data[4] = bytes[3]
    }
    withUnsafeBytes(of: y.littleEndian) { bytes in
      data[5] = bytes[0]; data[6] = bytes[1]; data[7] = bytes[2]; data[8] = bytes[3]
    }
    data[9] = buttons.rawValue
    return data
  }

  // Relative mouse: dx, dy in -128...127
  static func mouseReport(dx: Int8, dy: Int8, buttons: MouseButton) -> Data {
    Data([
      MessageType.mouseReport.rawValue,
      UInt8(bitPattern: dx),
      UInt8(bitPattern: dy),
      buttons.rawValue
    ])
  }

  static func wheelReport(y: Int8, x: Int8 = 0) -> Data {
    Data([
      MessageType.wheelReport.rawValue,
      UInt8(bitPattern: y),
      UInt8(bitPattern: x)
    ])
  }

  static func keyboardReport(modifier: ModifierKey, keys: [UInt8]) -> Data {
    var data = Data(capacity: 2 + keys.count)
    data.append(MessageType.keyboardReport.rawValue)
    data.append(modifier.rawValue)
    data.append(contentsOf: keys)
    return data
  }

  // Release all keys
  static func keyboardRelease() -> Data {
    keyboardReport(modifier: [], keys: [])
  }
}

// USB HID key codes
enum HIDKeyCode: UInt8 {
  case a = 0x04, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p, q, r, s, t, u, v, w, x, y, z
  case num1 = 0x1E, num2, num3, num4, num5, num6, num7, num8, num9
  case num0 = 0x27
  case enter = 0x28
  case escape = 0x29
  case backspace = 0x2A
  case tab = 0x2B
  case space = 0x2C
  case minus = 0x2D
  case equal = 0x2E
  case f1 = 0x3A, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12
  case printScreen = 0x46
  case scrollLock = 0x47
  case pauseBreak = 0x48
  case insert = 0x49
  case home = 0x4A
  case pageUp = 0x4B
  case delete = 0x4C
  case end = 0x4D
  case pageDown = 0x4E
  case rightArrow = 0x4F
  case leftArrow = 0x50
  case downArrow = 0x51
  case upArrow = 0x52
  case numLock = 0x53

  static func from(character: Character) -> (key: HIDKeyCode?, modifier: HIDService.ModifierKey) {
    switch character.lowercased() {
    case "a": return (.a, character.isUppercase ? .leftShift : [])
    case "b": return (.b, character.isUppercase ? .leftShift : [])
    case "c": return (.c, character.isUppercase ? .leftShift : [])
    case "d": return (.d, character.isUppercase ? .leftShift : [])
    case "e": return (.e, character.isUppercase ? .leftShift : [])
    case "f": return (.f, character.isUppercase ? .leftShift : [])
    case "g": return (.g, character.isUppercase ? .leftShift : [])
    case "h": return (.h, character.isUppercase ? .leftShift : [])
    case "i": return (.i, character.isUppercase ? .leftShift : [])
    case "j": return (.j, character.isUppercase ? .leftShift : [])
    case "k": return (.k, character.isUppercase ? .leftShift : [])
    case "l": return (.l, character.isUppercase ? .leftShift : [])
    case "m": return (.m, character.isUppercase ? .leftShift : [])
    case "n": return (.n, character.isUppercase ? .leftShift : [])
    case "o": return (.o, character.isUppercase ? .leftShift : [])
    case "p": return (.p, character.isUppercase ? .leftShift : [])
    case "q": return (.q, character.isUppercase ? .leftShift : [])
    case "r": return (.r, character.isUppercase ? .leftShift : [])
    case "s": return (.s, character.isUppercase ? .leftShift : [])
    case "t": return (.t, character.isUppercase ? .leftShift : [])
    case "u": return (.u, character.isUppercase ? .leftShift : [])
    case "v": return (.v, character.isUppercase ? .leftShift : [])
    case "w": return (.w, character.isUppercase ? .leftShift : [])
    case "x": return (.x, character.isUppercase ? .leftShift : [])
    case "y": return (.y, character.isUppercase ? .leftShift : [])
    case "z": return (.z, character.isUppercase ? .leftShift : [])
    case "1", "!": return (.num1, character == "!" ? .leftShift : [])
    case "2", "@": return (.num2, character == "@" ? .leftShift : [])
    case "3", "#": return (.num3, character == "#" ? .leftShift : [])
    case "4", "$": return (.num4, character == "$" ? .leftShift : [])
    case "5", "%": return (.num5, character == "%" ? .leftShift : [])
    case "6", "^": return (.num6, character == "^" ? .leftShift : [])
    case "7", "&": return (.num7, character == "&" ? .leftShift : [])
    case "8", "*": return (.num8, character == "*" ? .leftShift : [])
    case "9", "(": return (.num9, character == "(" ? .leftShift : [])
    case "0", ")": return (.num0, character == ")" ? .leftShift : [])
    case " ": return (.space, [])
    case "\n": return (.enter, [])
    case "\t": return (.tab, [])
    default: return (nil, [])
    }
  }
}
