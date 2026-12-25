import Foundation
import Testing
@testable import JetKVMCore

/// Byte-for-byte checks against the firmware's `internal/hidrpc` wire format.
@Suite("HID RPC wire format")
struct HIDProtocolTests {
  @Test("Handshake is the type byte followed by the protocol version")
  func handshake() {
    #expect(Array(HIDService.handshake()) == [0x01, 0x01])
  }

  @Test("Pointer reports carry big-endian int32 coordinates")
  func pointerReport() {
    let data = Array(HIDService.pointerReport(x: 32767, y: 0, buttons: .left))
    #expect(data.count == 10)
    #expect(data[0] == 0x03)
    #expect(Array(data[1...4]) == [0x00, 0x00, 0x7F, 0xFF])
    #expect(Array(data[5...8]) == [0x00, 0x00, 0x00, 0x00])
    #expect(data[9] == 0x01)
  }

  @Test("Pointer reports round-trip an arbitrary coordinate")
  func pointerReportArbitrary() {
    let data = Array(HIDService.pointerReport(x: 0x01020304, y: 0x05060708, buttons: []))
    #expect(Array(data[1...8]) == [0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08])
  }

  @Test("Relative mouse reports encode negative deltas as two's complement")
  func mouseReport() {
    let data = Array(HIDService.mouseReport(dx: -1, dy: -128, buttons: .right))
    #expect(data == [0x06, 0xFF, 0x80, 0x02])
  }

  @Test("Keyboard reports put the modifier before the key buffer")
  func keyboardReport() {
    let data = Array(HIDService.keyboardReport(modifier: [.leftCtrl, .leftAlt], keys: [0x4C]))
    #expect(data == [0x02, 0x05, 0x4C])
  }

  @Test("Releasing the keyboard sends an empty key buffer")
  func keyboardRelease() {
    #expect(Array(HIDService.keyboardRelease()) == [0x02, 0x00])
  }

  @Test("The key buffer never exceeds the firmware's six-key limit")
  func keyBufferIsCapped() {
    let data = HIDService.keyboardReport(modifier: [], keys: [1, 2, 3, 4, 5, 6, 7, 8])
    #expect(data.count == 8)
    #expect(Array(data) == [0x02, 0x00, 1, 2, 3, 4, 5, 6])
  }

  @Test("Keypress reports include the pressed flag")
  func keypressReport() {
    #expect(Array(HIDService.keypressReport(key: .a, pressed: true)) == [0x05, 0x04, 0x01])
    #expect(Array(HIDService.keypressReport(key: .a, pressed: false)) == [0x05, 0x04, 0x00])
  }

  @Test("Modifier bits match the USB HID layout")
  func modifierBits() {
    #expect(HIDService.ModifierKey.leftCtrl.rawValue == 0x01)
    #expect(HIDService.ModifierKey.leftShift.rawValue == 0x02)
    #expect(HIDService.ModifierKey.leftAlt.rawValue == 0x04)
    #expect(HIDService.ModifierKey.leftMeta.rawValue == 0x08)
  }
}

@Suite("US keyboard mapping")
struct KeyMappingTests {
  @Test("Lowercase letters need no modifier")
  func lowercase() {
    let mapped = HIDKeyCode.from(character: "k")
    #expect(mapped.key == .k)
    #expect(mapped.modifier.isEmpty)
  }

  @Test("Uppercase letters add shift")
  func uppercase() {
    let mapped = HIDKeyCode.from(character: "K")
    #expect(mapped.key == .k)
    #expect(mapped.modifier.contains(.leftShift))
  }

  @Test("Shifted punctuation maps to its unshifted key plus shift", arguments: [
    ("!", HIDKeyCode.num1), ("@", .num2), ("#", .num3), ("$", .num4), ("%", .num5),
    ("^", .num6), ("&", .num7), ("*", .num8), ("(", .num9), (")", .num0),
    ("_", .minus), ("+", .equal), (":", .semicolon), ("?", .slash), ("~", .grave)
  ])
  func shiftedPunctuation(character: String, expected: HIDKeyCode) {
    let mapped = HIDKeyCode.from(character: Character(character))
    #expect(mapped.key == expected)
    #expect(mapped.modifier.contains(.leftShift))
  }

  @Test("Unshifted punctuation maps without shift", arguments: [
    ("-", HIDKeyCode.minus), ("=", .equal), ("[", .leftBracket), ("]", .rightBracket),
    (";", .semicolon), ("'", .quote), ("`", .grave), (",", .comma), (".", .period), ("/", .slash)
  ])
  func unshiftedPunctuation(character: String, expected: HIDKeyCode) {
    let mapped = HIDKeyCode.from(character: Character(character))
    #expect(mapped.key == expected)
    #expect(mapped.modifier.isEmpty)
  }

  @Test("Whitespace maps to the matching keys")
  func whitespace() {
    #expect(HIDKeyCode.from(character: " ").key == .space)
    #expect(HIDKeyCode.from(character: "\n").key == .enter)
    #expect(HIDKeyCode.from(character: "\t").key == .tab)
  }

  @Test("Characters outside the US layout are skipped rather than mistyped")
  func unsupportedCharacter() {
    #expect(HIDKeyCode.from(character: "€").key == nil)
    #expect(HIDKeyCode.from(character: "ß").key == nil)
  }
}

@Suite("Wheel report")
struct WheelReportTests {
  @Test("A wheel report is type 0x04 followed by signed vertical then horizontal clicks")
  func layout() {
    #expect(HIDService.wheelReport(deltaY: 3) == Data([0x04, 0x03, 0x00]))
    #expect(HIDService.wheelReport(deltaY: -1, deltaX: 2) == Data([0x04, 0xFF, 0x02]))
  }
}
