import SwiftUI

/// Types text on the remote computer one key at a time.
///
/// The emulated keyboard reports state, not characters, so each character needs a
/// press report followed by a release. Repeating the same character twice in a row
/// also needs an explicit release in between or the host sees a single keystroke.
enum KeyboardSender {
  static let keyDelay: Duration = .milliseconds(12)

  /// Types `text` using the keys that produce each character on the
  /// computer's keyboard layout. Characters the layout can't type are skipped.
  static func type(
    _ text: String,
    layout: KeyboardLayout = .usEnglish,
    platform: HostPlatform = .windows,
    using manager: WebRTCManager
  ) async {
    for character in text {
      guard let keystrokes = layout.keystrokes(for: character, on: platform) else { continue }
      for keystroke in keystrokes {
        manager.sendKeyboard(modifier: keystroke.modifier, keys: [keystroke.key.rawValue])
        try? await Task.sleep(for: keyDelay)
        manager.sendKeyboardRelease()
        try? await Task.sleep(for: keyDelay)
      }
    }
  }

  static func press(
    _ key: HIDKeyCode,
    modifier: HIDService.ModifierKey,
    using manager: WebRTCManager
  ) async {
    manager.sendKeyboard(modifier: modifier, keys: [key.rawValue])
    try? await Task.sleep(for: .milliseconds(60))
    manager.sendKeyboardRelease()
  }
}

struct KeyboardPanelView: View {
  let session: KVMSession
  @State private var inputText = ""
  @State private var stickyModifiers: HIDService.ModifierKey = []
  @FocusState private var textFieldFocused: Bool
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme

  private let functionKeys: [(String, HIDKeyCode)] = [
    ("F1", .f1), ("F2", .f2), ("F3", .f3), ("F4", .f4), ("F5", .f5), ("F6", .f6),
    ("F7", .f7), ("F8", .f8), ("F9", .f9), ("F10", .f10), ("F11", .f11), ("F12", .f12)
  ]

  private let navigationKeys: [(String, String, HIDKeyCode)] = [
    ("Esc", "escape", .escape), ("Tab", "arrow.right.to.line", .tab),
    ("Enter", "return", .enter), ("Space", "space", .space),
    ("Del", "delete.right", .delete), ("Bksp", "delete.left", .backspace),
    ("Ins", "text.insert", .insert), ("Home", "arrow.up.to.line", .home),
    ("End", "arrow.down.to.line", .end), ("PgUp", "arrow.up.doc", .pageUp),
    ("PgDn", "arrow.down.doc", .pageDown), ("PrtSc", "camera", .printScreen)
  ]

  private let shortcuts: [(String, HIDService.ModifierKey, HIDKeyCode)] = [
    ("Ctrl+Alt+Del", [.leftCtrl, .leftAlt], .delete),
    ("Ctrl+C", .leftCtrl, .c), ("Ctrl+V", .leftCtrl, .v),
    ("Ctrl+X", .leftCtrl, .x), ("Ctrl+Z", .leftCtrl, .z),
    ("Ctrl+A", .leftCtrl, .a), ("Ctrl+S", .leftCtrl, .s),
    ("Alt+Tab", .leftAlt, .tab), ("Alt+F4", .leftAlt, .f4),
    ("Win+D", .leftMeta, .d), ("Win+E", .leftMeta, .e),
    ("Win+L", .leftMeta, .l), ("Win+R", .leftMeta, .r)
  ]

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        if !session.canSendInput {
          Label(
            "Waiting for the device's keyboard channel…",
            systemImage: "exclamationmark.circle"
          )
          .font(.footnote)
          .foregroundStyle(.secondary)
          .padding(.horizontal, 16)
        }

        HStack(spacing: 8) {
          if #available(iOS 26.0, *) {
            TextField("Type to send…", text: $inputText)
              .textFieldStyle(.plain)
              .padding(.horizontal, 12)
              .padding(.vertical, 8)
              .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
              .autocorrectionDisabled()
              .textInputAutocapitalization(.never)
              .focused($textFieldFocused)
              .onSubmit(sendText)
          } else {
            TextField("Type to send…", text: $inputText)
              .textFieldStyle(.roundedBorder)
              .autocorrectionDisabled()
              .textInputAutocapitalization(.never)
              .focused($textFieldFocused)
              .onSubmit(sendText)
          }
          Button("Send", systemImage: "paperplane.fill", action: sendText)
            .labelStyle(.iconOnly)
            .keyboardButtonStyle(isProminent: true)
            .tint(theme.accent)
            .disabled(inputText.isEmpty || !session.canSendInput)
        }
        .padding(.horizontal, 16)

        keySection("Modifiers") {
          ForEach(modifierOptions, id: \.0) { label, modifier in
            Toggle(label, isOn: modifierBinding(modifier))
              .toggleStyle(.button)
              .keyboardButtonStyle()
              .foregroundStyle(stickyModifiers.contains(modifier) ? .white : theme.controlTint(for: colorScheme))
              .tint(theme.accent)
              .font(.footnote.weight(.medium))
          }
        }

        keySection("Navigation") {
          ForEach(navigationKeys, id: \.0) { label, _, key in
            keyButton(label, key: key)
          }
        }

        keySection("Arrows") {
          keyButton("↑", key: .upArrow)
          keyButton("↓", key: .downArrow)
          keyButton("←", key: .leftArrow)
          keyButton("→", key: .rightArrow)
        }

        keySection("Function keys") {
          ForEach(functionKeys, id: \.0) { label, key in
            keyButton(label, key: key)
          }
        }

        keySection("Shortcuts") {
          ForEach(shortcuts, id: \.0) { label, modifier, key in
            Button(label) { send(key: key, modifier: modifier) }
              .keyboardButtonStyle()
              .foregroundStyle(theme.controlTint(for: colorScheme))
              .font(.footnote.weight(.medium))
              .disabled(!session.canSendInput)
          }
        }
      }
      .padding(.vertical, 16)
    }
  }

  private var modifierOptions: [(String, HIDService.ModifierKey)] {
    [("Ctrl", .leftCtrl), ("Alt", .leftAlt), ("Shift", .leftShift), ("Cmd", .leftMeta)]
  }

  @ViewBuilder
  private func keySection<Content: View>(
    _ title: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
      ScrollView(.horizontal, showsIndicators: false) {
        if #available(iOS 26.0, *) {
          GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
              content()
            }
            .padding(.horizontal, 16)
          }
        } else {
          HStack(spacing: 8) {
            content()
          }
          .padding(.horizontal, 16)
        }
      }
    }
  }

  private func keyButton(_ label: String, key: HIDKeyCode) -> some View {
    Button(label) { send(key: key, modifier: stickyModifiers) }
      .keyboardButtonStyle()
      .foregroundStyle(theme.controlTint(for: colorScheme))
      .font(.footnote.weight(.medium).monospaced())
      .disabled(!session.canSendInput)
  }

  private func modifierBinding(_ modifier: HIDService.ModifierKey) -> Binding<Bool> {
    Binding(
      get: { stickyModifiers.contains(modifier) },
      set: { isOn in
        if isOn {
          stickyModifiers.insert(modifier)
        } else {
          stickyModifiers.remove(modifier)
        }
      }
    )
  }

  private func sendText() {
    guard !inputText.isEmpty, session.canSendInput else { return }
    let text = inputText
    inputText = ""
    session.type(text)
  }

  /// Sends the key with any sticky modifiers, then clears them the way a
  /// one-shot modifier behaves on an on-screen keyboard.
  private func send(key: HIDKeyCode, modifier: HIDService.ModifierKey) {
    guard session.canSendInput else { return }
    Task {
      await KeyboardSender.press(key, modifier: modifier, using: session.manager)
      await MainActor.run { stickyModifiers = [] }
    }
  }
}


private extension View {
  @ViewBuilder
  func keyboardButtonStyle(isProminent: Bool = false) -> some View {
    if #available(iOS 26.0, *) {
      if isProminent {
        self.buttonStyle(.glassProminent)
      } else {
        self.buttonStyle(.glass)
      }
    } else {
      if isProminent {
        self.buttonStyle(.borderedProminent)
      } else {
        self.buttonStyle(.bordered)
      }
    }
  }
}
