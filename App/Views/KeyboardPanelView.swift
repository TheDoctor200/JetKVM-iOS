import SwiftUI

struct KeyboardPanelView: View {
  let session: KVMSession
  @State private var inputText = ""
  @State private var activeModifiers: HIDService.ModifierKey = []
  @FocusState private var textFieldFocused: Bool

  var body: some View {
    VStack(spacing: 0) {
      // Text input bar
      HStack(spacing: 8) {
        TextField("Type to send…", text: $inputText)
          .textFieldStyle(.roundedBorder)
          .autocorrectionDisabled()
          .autocapitalization(.none)
          .focused($textFieldFocused)
          .onSubmit { sendText() }

        Button("Send") { sendText() }
          .buttonStyle(.borderedProminent)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)

      Divider()

      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          modifierButton("Ctrl", modifier: .leftCtrl)
          modifierButton("Alt", modifier: .leftAlt)
          modifierButton("Shift", modifier: .leftShift)
          modifierButton("Meta", modifier: .leftMeta)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
      }

      Divider()

      // Function keys
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          keyButton("Esc", key: .escape)
          ForEach(Array(zip(1...12, [HIDKeyCode.f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12])), id: \.0) { num, code in
            keyButton("F\(num)", key: code)
          }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
      }

      Divider()

      // Navigation and special keys
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          keyButton("Tab", key: .tab)
          keyButton("Del", key: .delete)
          keyButton("Ins", key: .insert)
          keyButton("Home", key: .home)
          keyButton("End", key: .end)
          keyButton("PgUp", key: .pageUp)
          keyButton("PgDn", key: .pageDown)
          keyButton("↑", key: .upArrow)
          keyButton("↓", key: .downArrow)
          keyButton("←", key: .leftArrow)
          keyButton("→", key: .rightArrow)
          keyButton("PrtSc", key: .printScreen)
          keyButton("NumLk", key: .numLock)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
      }

      Divider()

      // Shortcuts
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          shortcutButton("Ctrl+Alt+Del") {
            sendCombo(modifier: [.leftCtrl, .leftAlt], key: .delete)
          }
          shortcutButton("Ctrl+C") { sendCombo(modifier: .leftCtrl, key: .c) }
          shortcutButton("Ctrl+V") { sendCombo(modifier: .leftCtrl, key: .v) }
          shortcutButton("Ctrl+Z") { sendCombo(modifier: .leftCtrl, key: .z) }
          shortcutButton("Ctrl+A") { sendCombo(modifier: .leftCtrl, key: .a) }
          shortcutButton("Ctrl+X") { sendCombo(modifier: .leftCtrl, key: .x) }
          shortcutButton("Alt+F4") { sendCombo(modifier: .leftAlt, key: .f4) }
          shortcutButton("Alt+Tab") { sendCombo(modifier: .leftAlt, key: .tab) }
          shortcutButton("Win+D") { sendCombo(modifier: .leftMeta, key: .d) }
          shortcutButton("Win+L") { sendCombo(modifier: .leftMeta, key: .l) }
          shortcutButton("Win+R") { sendCombo(modifier: .leftMeta, key: .r) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
      }
    }
    .background(Color(uiColor: .systemGroupedBackground))
  }

  @ViewBuilder
  private func modifierButton(_ label: String, modifier: HIDService.ModifierKey) -> some View {
    let active = activeModifiers.contains(modifier)
    Button(label) {
      if active {
        activeModifiers.remove(modifier)
      } else {
        activeModifiers.insert(modifier)
      }
    }
    .buttonStyle(.bordered)
    .tint(active ? .accentColor : .secondary)
    .foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
  }

  @ViewBuilder
  private func keyButton(_ label: String, key: HIDKeyCode) -> some View {
    Button(label) {
      sendKey(key)
    }
    .buttonStyle(.bordered)
    .monospaced()
  }

  @ViewBuilder
  private func shortcutButton(_ label: String, action: @escaping () -> Void) -> some View {
    Button(label, action: action)
      .buttonStyle(.bordered)
      .tint(.orange)
  }

  private func sendText() {
    guard !inputText.isEmpty else { return }
    for char in inputText {
      let (keyCode, modifier) = HIDKeyCode.from(character: char)
      guard let code = keyCode else { continue }
      session.manager.sendKeyboard(modifier: modifier, keys: [code.rawValue])
      Thread.sleep(forTimeInterval: 0.02)
      session.manager.sendKeyboardRelease()
    }
    inputText = ""
  }

  private func sendKey(_ key: HIDKeyCode) {
    session.manager.sendKeyboard(modifier: activeModifiers, keys: [key.rawValue])
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      session.manager.sendKeyboardRelease()
      self.activeModifiers = []
    }
  }

  private func sendCombo(modifier: HIDService.ModifierKey, key: HIDKeyCode) {
    session.manager.sendKeyboard(modifier: modifier, keys: [key.rawValue])
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      session.manager.sendKeyboardRelease()
    }
  }
}
