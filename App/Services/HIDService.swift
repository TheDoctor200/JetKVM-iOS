import Foundation

/// Binary HID RPC protocol spoken over the `hidrpc` data channels.
///
/// Message layout matches the firmware's `internal/hidrpc` package: one type byte
/// followed by the payload. The firmware accepts input on this channel as soon
/// as it's open; the handshake only moves its status reports onto it.
struct HIDService {
  static let protocolVersion: UInt8 = 0x01

  enum MessageType: UInt8 {
    case handshake = 0x01
    case keyboardReport = 0x02
    case pointerReport = 0x03
    case wheelReport = 0x04
    case keypressReport = 0x05
    case mouseReport = 0x06
    case keyboardMacroReport = 0x07
    case cancelKeyboardMacro = 0x08
    case keypressKeepAlive = 0x09
    case keyboardLedState = 0x32
    case keysDownState = 0x33
    case keyboardMacroState = 0x34
  }

  struct ModifierKey: OptionSet, Sendable {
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

  struct MouseButton: OptionSet, Sendable {
    var rawValue: UInt8
    static let left   = MouseButton(rawValue: 1 << 0)
    static let right  = MouseButton(rawValue: 1 << 1)
    static let middle = MouseButton(rawValue: 1 << 2)
  }

  static func handshake() -> Data {
    Data([MessageType.handshake.rawValue, protocolVersion])
  }

  /// Absolute pointer position. X and Y are big-endian int32 in the 0...32767 range
  /// that the emulated absolute-mouse HID descriptor declares.
  static func pointerReport(x: Int32, y: Int32, buttons: MouseButton) -> Data {
    var data = Data(count: 10)
    data[0] = MessageType.pointerReport.rawValue
    withUnsafeBytes(of: x.bigEndian) { bytes in
      data[1] = bytes[0]; data[2] = bytes[1]; data[3] = bytes[2]; data[4] = bytes[3]
    }
    withUnsafeBytes(of: y.bigEndian) { bytes in
      data[5] = bytes[0]; data[6] = bytes[1]; data[7] = bytes[2]; data[8] = bytes[3]
    }
    data[9] = buttons.rawValue
    return data
  }

  /// Relative mouse movement, each axis clamped to a signed byte.
  static func mouseReport(dx: Int8, dy: Int8, buttons: MouseButton) -> Data {
    Data([
      MessageType.mouseReport.rawValue,
      UInt8(bitPattern: dx),
      UInt8(bitPattern: dy),
      buttons.rawValue
    ])
  }

  /// Full keyboard state: one modifier byte plus up to six concurrently held keys.
  static func keyboardReport(modifier: ModifierKey, keys: [UInt8]) -> Data {
    var data = Data(capacity: 2 + keys.count)
    data.append(MessageType.keyboardReport.rawValue)
    data.append(modifier.rawValue)
    data.append(contentsOf: keys.prefix(6))
    return data
  }

  static func keyboardRelease() -> Data {
    keyboardReport(modifier: [], keys: [])
  }

  static func keypressReport(key: HIDKeyCode, pressed: Bool) -> Data {
    Data([MessageType.keypressReport.rawValue, key.rawValue, pressed ? 1 : 0])
  }

  /// Scroll wheel: signed vertical then horizontal clicks.
  static func wheelReport(deltaY: Int8, deltaX: Int8 = 0) -> Data {
    Data([MessageType.wheelReport.rawValue, UInt8(bitPattern: deltaY), UInt8(bitPattern: deltaX)])
  }

  /// Tells the firmware a held key is still held so it does not auto-release it.
  static func keypressKeepAlive() -> Data {
    Data([MessageType.keypressKeepAlive.rawValue])
  }
}

/// USB HID usage IDs for a US keyboard.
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
  case leftBracket = 0x2F
  case rightBracket = 0x30
  case backslash = 0x31
  /// The key left of Enter on ISO keyboards (# on German layouts).
  case nonUSHash = 0x32
  case semicolon = 0x33
  case quote = 0x34
  case grave = 0x35
  case comma = 0x36
  case period = 0x37
  case slash = 0x38
  case capsLock = 0x39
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
  /// The extra key beside left Shift on ISO keyboards (< on German layouts).
  case nonUSBackslash = 0x64
  case leftControl = 0xE0
  case leftShift = 0xE1
  case leftAlt = 0xE2
  case leftMeta = 0xE3
  case rightControl = 0xE4
  case rightShift = 0xE5
  case rightAlt = 0xE6
  case rightMeta = 0xE7

  static let leftCtrl: HIDKeyCode = .leftControl
  static let rightCtrl: HIDKeyCode = .rightControl

  /// Maps a typed character to the key and modifier that produce it on a US layout.
  /// Characters outside that layout return a nil key and are skipped by callers.
  static func from(character: Character) -> (key: HIDKeyCode?, modifier: HIDService.ModifierKey) {
    if let unshifted = unshiftedKeys[character] {
      return (unshifted, [])
    }
    if let shifted = shiftedKeys[character] {
      return (shifted, .leftShift)
    }
    if character.isUppercase, let lower = character.lowercased().first,
       let key = unshiftedKeys[lower] {
      return (key, .leftShift)
    }
    return (nil, [])
  }

  private static let unshiftedKeys: [Character: HIDKeyCode] = [
    "a": .a, "b": .b, "c": .c, "d": .d, "e": .e, "f": .f, "g": .g, "h": .h, "i": .i,
    "j": .j, "k": .k, "l": .l, "m": .m, "n": .n, "o": .o, "p": .p, "q": .q, "r": .r,
    "s": .s, "t": .t, "u": .u, "v": .v, "w": .w, "x": .x, "y": .y, "z": .z,
    "1": .num1, "2": .num2, "3": .num3, "4": .num4, "5": .num5,
    "6": .num6, "7": .num7, "8": .num8, "9": .num9, "0": .num0,
    " ": .space, "\n": .enter, "\r": .enter, "\t": .tab,
    "-": .minus, "=": .equal, "[": .leftBracket, "]": .rightBracket,
    "\\": .backslash, ";": .semicolon, "'": .quote, "`": .grave,
    ",": .comma, ".": .period, "/": .slash
  ]

  private static let shiftedKeys: [Character: HIDKeyCode] = [
    "!": .num1, "@": .num2, "#": .num3, "$": .num4, "%": .num5,
    "^": .num6, "&": .num7, "*": .num8, "(": .num9, ")": .num0,
    "_": .minus, "+": .equal, "{": .leftBracket, "}": .rightBracket,
    "|": .backslash, ":": .semicolon, "\"": .quote, "~": .grave,
    "<": .comma, ">": .period, "?": .slash
  ]
}
import GameController
import Foundation

public enum GamepadDpadMode: String, CaseIterable, Identifiable {
  case wasd = "WASD"
  case arrows = "Arrows"

  public var id: String { rawValue }
}

public protocol HIDDataSender: AnyObject {
  func sendHIDData(_ data: Data, reliable: Bool)
}

extension HIDDataSender {
  public func sendHIDData(_ data: Data) {
    sendHIDData(data, reliable: true)
  }
}

@MainActor
class GameControllerService: ObservableObject {
  static let shared = GameControllerService()

  @Published var isVirtualGamepadVisible = false
  @Published var connectedControllerName: String? = nil
  @Published var dpadMode: GamepadDpadMode = .wasd

  var isVirtualControllerConnected: Bool {
    isVirtualGamepadVisible
  }

  private weak var manager: (any HIDDataSender)?
  private var activePressedKeys: Set<HIDKeyCode> = []
  private var isObservingControllers = false

  func setManager(_ manager: any HIDDataSender) {
    self.manager = manager
    startListeningForPhysicalControllers()
  }

  func connectVirtualController(manager: any HIDDataSender) {
    self.manager = manager
    isVirtualGamepadVisible = true
    startListeningForPhysicalControllers()
  }

  func disconnectVirtualController() {
    isVirtualGamepadVisible = false
    releaseAllKeys()
  }

  func hideVirtualGamepad() {
    disconnectVirtualController()
  }

  func toggleVirtualGamepad(manager: any HIDDataSender) {
    self.manager = manager
    isVirtualGamepadVisible.toggle()
    startListeningForPhysicalControllers()
    if !isVirtualGamepadVisible {
      releaseAllKeys()
    }
  }

  func sendKey(_ key: HIDKeyCode, pressed: Bool) {
    guard let manager = manager else { return }
    if pressed {
      activePressedKeys.insert(key)
    } else {
      activePressedKeys.remove(key)
    }
    manager.sendHIDData(HIDService.keypressReport(key: key, pressed: pressed))
  }

  func pulseKey(_ key: HIDKeyCode, durationMs: UInt64 = 60) {
    sendKey(key, pressed: true)
    Task {
      try? await Task.sleep(nanoseconds: durationMs * 1_000_000)
      sendKey(key, pressed: false)
    }
  }

  func sendDirection(up: Bool, down: Bool, left: Bool, right: Bool) {
    switch dpadMode {
    case .wasd:
      sendKey(.w, pressed: up)
      sendKey(.s, pressed: down)
      sendKey(.a, pressed: left)
      sendKey(.d, pressed: right)
    case .arrows:
      sendKey(.upArrow, pressed: up)
      sendKey(.downArrow, pressed: down)
      sendKey(.leftArrow, pressed: left)
      sendKey(.rightArrow, pressed: right)
    }
  }

  func releaseAllKeys() {
    guard let manager = manager else { return }
    for key in activePressedKeys {
      manager.sendHIDData(HIDService.keypressReport(key: key, pressed: false))
    }
    activePressedKeys.removeAll()
  }

  func startListeningForPhysicalControllers() {
    guard !isObservingControllers else { return }
    isObservingControllers = true

    NotificationCenter.default.addObserver(self, selector: #selector(controllerDidConnect(_:)), name: .GCControllerDidConnect, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(controllerDidDisconnect(_:)), name: .GCControllerDidDisconnect, object: nil)

    if let first = GCController.controllers().first {
      configureController(first)
    }
  }

  @objc private func controllerDidConnect(_ notification: Notification) {
    guard let controller = notification.object as? GCController else { return }
    configureController(controller)
  }

  @objc private func controllerDidDisconnect(_ notification: Notification) {
    if GCController.controllers().isEmpty {
      connectedControllerName = nil
      releaseAllKeys()
    }
  }

  private func configureController(_ controller: GCController) {
    connectedControllerName = controller.vendorName ?? "Gamepad"
    guard let gamepad = controller.extendedGamepad else { return }

    // Action buttons
    gamepad.buttonA.valueChangedHandler = { [weak self] _, _, pressed in
      self?.sendKey(.space, pressed: pressed)
    }
    gamepad.buttonB.valueChangedHandler = { [weak self] _, _, pressed in
      self?.sendKey(.escape, pressed: pressed)
    }
    gamepad.buttonX.valueChangedHandler = { [weak self] _, _, pressed in
      self?.sendKey(.e, pressed: pressed)
    }
    gamepad.buttonY.valueChangedHandler = { [weak self] _, _, pressed in
      self?.sendKey(.tab, pressed: pressed)
    }

    // Bumpers and triggers
    gamepad.leftShoulder.valueChangedHandler = { [weak self] _, _, pressed in
      self?.sendKey(.leftShift, pressed: pressed)
    }
    gamepad.rightShoulder.valueChangedHandler = { [weak self] _, _, pressed in
      self?.sendKey(.leftCtrl, pressed: pressed)
    }
    gamepad.leftTrigger.valueChangedHandler = { [weak self] _, value, _ in
      self?.sendKey(.leftAlt, pressed: value > 0.3)
    }
    gamepad.rightTrigger.valueChangedHandler = { [weak self] _, value, _ in
      self?.sendKey(.space, pressed: value > 0.3)
    }

    // D-Pad
    gamepad.dpad.up.valueChangedHandler = { [weak self] _, _, pressed in
      guard let self = self else { return }
      self.sendKey(self.dpadMode == .wasd ? .w : .upArrow, pressed: pressed)
    }
    gamepad.dpad.down.valueChangedHandler = { [weak self] _, _, pressed in
      guard let self = self else { return }
      self.sendKey(self.dpadMode == .wasd ? .s : .downArrow, pressed: pressed)
    }
    gamepad.dpad.left.valueChangedHandler = { [weak self] _, _, pressed in
      guard let self = self else { return }
      self.sendKey(self.dpadMode == .wasd ? .a : .leftArrow, pressed: pressed)
    }
    gamepad.dpad.right.valueChangedHandler = { [weak self] _, _, pressed in
      guard let self = self else { return }
      self.sendKey(self.dpadMode == .wasd ? .d : .rightArrow, pressed: pressed)
    }

    // Left analog stick
    gamepad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
      guard let self = self else { return }
      let threshold: Float = 0.35
      self.sendDirection(
        up: y > threshold,
        down: y < -threshold,
        left: x < -threshold,
        right: x > threshold
      )
    }

    // Right analog stick -> Mouse Look!
    gamepad.rightThumbstick.valueChangedHandler = { [weak self] _, x, y in
      guard let self = self else { return }
      let sensitivity: Float = 14.0
      let dx = Int8(clamping: Int(x * sensitivity))
      let dy = Int8(clamping: Int(-y * sensitivity))
      if dx != 0 || dy != 0 {
        self.sendRelativeMouse(dx: dx, dy: dy)
      }
    }

    // Menu and options
    gamepad.buttonMenu.valueChangedHandler = { [weak self] _, _, pressed in
      self?.sendKey(.escape, pressed: pressed)
    }
    gamepad.buttonOptions?.valueChangedHandler = { [weak self] _, _, pressed in
      self?.sendKey(.tab, pressed: pressed)
    }
  }

  func sendMouseClick(button: HIDService.MouseButton, pressed: Bool) {
    guard let manager = manager else { return }
    let buttons = pressed ? button : []
    manager.sendHIDData(HIDService.mouseReport(dx: 0, dy: 0, buttons: buttons), reliable: true)
  }

  func sendRelativeMouse(dx: Int8, dy: Int8, buttons: HIDService.MouseButton = []) {
    guard let manager = manager else { return }
    manager.sendHIDData(HIDService.mouseReport(dx: dx, dy: dy, buttons: buttons), reliable: !buttons.isEmpty)
  }
}
