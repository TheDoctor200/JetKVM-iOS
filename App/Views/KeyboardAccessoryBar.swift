import SwiftUI

/// The row above the live keyboard with the keys a phone keyboard lacks.
///
/// Styled like system keyboard keys so it reads as part of the keyboard rather
/// than as app chrome.
struct KeyboardAccessoryBar: View {
  let model: SoftKeyboardModel

  private let functionKeys: [(String, HIDKeyCode)] = [
    ("F1", .f1), ("F2", .f2), ("F3", .f3), ("F4", .f4), ("F5", .f5), ("F6", .f6),
    ("F7", .f7), ("F8", .f8), ("F9", .f9), ("F10", .f10), ("F11", .f11), ("F12", .f12)
  ]

  private let navigationKeys: [(String, String, HIDKeyCode)] = [
    ("Forward Delete", "delete.right", .delete),
    ("Insert", "text.insert", .insert),
    ("Home", "arrow.up.to.line", .home),
    ("End", "arrow.down.to.line", .end),
    ("Page Up", "chevron.up.2", .pageUp),
    ("Page Down", "chevron.down.2", .pageDown),
    ("Print Screen", "camera.viewfinder", .printScreen)
  ]

  var body: some View {
    HStack(spacing: 6) {
      ScrollView(.horizontal) {
        HStack(spacing: 6) {
          key("Esc", systemImage: "escape") { model.press(.escape) }
          key("Tab", systemImage: "arrow.right.to.line") { model.press(.tab) }

          modifier("Ctrl", systemImage: "control", .leftCtrl)
          modifier(model.hostPlatform.altKeyName, systemImage: "option", .leftAlt)
          modifier(model.hostPlatform.metaKeyName, systemImage: "command", .leftMeta)
          modifier("Shift", systemImage: "shift", .leftShift)

          key("Left", systemImage: "arrow.left") { model.press(.leftArrow) }
          key("Up", systemImage: "arrow.up") { model.press(.upArrow) }
          key("Down", systemImage: "arrow.down") { model.press(.downArrow) }
          key("Right", systemImage: "arrow.right") { model.press(.rightArrow) }

          Menu {
            ForEach(functionKeys, id: \.0) { title, code in
              Button(title) { model.press(code) }
            }
          } label: {
            keyFace(Text("Fn").font(.system(size: 15, weight: .medium)), isLatched: false)
          }
          .accessibilityLabel("Function keys")

          Menu {
            ForEach(navigationKeys, id: \.0) { title, symbol, code in
              Button(title, systemImage: symbol) { model.press(code) }
            }
          } label: {
            keyFace(Image(systemName: "ellipsis"), isLatched: false)
          }
          .accessibilityLabel("More keys")

          key("Type Clipboard", systemImage: "doc.on.clipboard") { model.typeClipboard() }
          key("All Keys", systemImage: "keyboard") { model.onOpenKeyPanel() }
        }
        .padding(.horizontal, 8)
      }
      .scrollIndicators(.hidden)

      Button {
        model.onDismiss()
      } label: {
        Image(systemName: "keyboard.chevron.compact.down")
          .font(.system(size: 17, weight: .medium))
          .frame(width: 40, height: 38)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .foregroundStyle(.primary)
      .accessibilityLabel("Hide Keyboard")
      .padding(.trailing, 6)
    }
    .frame(height: 50)
    .sensoryFeedback(.selection, trigger: model.stickyModifiers.rawValue)
  }

  private func key(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      keyFace(Image(systemName: systemImage), isLatched: false)
    }
    .buttonStyle(AccessoryKeyPressStyle())
    .accessibilityLabel(title)
  }

  private func modifier(_ title: String, systemImage: String, _ modifier: HIDService.ModifierKey) -> some View {
    let isLatched = model.isLatched(modifier)
    return Button {
      withAnimation(.snappy(duration: 0.2)) { model.toggle(modifier) }
    } label: {
      keyFace(
        HStack(spacing: 3) {
          Image(systemName: systemImage)
          Text(title).font(.system(size: 12, weight: .medium))
        },
        isLatched: isLatched
      )
    }
    .buttonStyle(AccessoryKeyPressStyle())
    .accessibilityLabel(title)
    .accessibilityAddTraits(isLatched ? .isSelected : [])
  }

  private func keyFace<Content: View>(_ content: Content, isLatched: Bool) -> some View {
    content
      .font(.system(size: 15, weight: .medium))
      .foregroundStyle(isLatched ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
      .padding(.horizontal, 10)
      .frame(minWidth: 40, minHeight: 36)
      .background {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
          .fill(isLatched ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.secondarySystemBackground)))
          .shadow(color: .black.opacity(0.25), radius: 0, y: 1)
      }
      .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
  }
}

/// Dips a key slightly while it's pressed, like a key travelling down.
private struct AccessoryKeyPressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.92 : 1)
      .brightness(configuration.isPressed ? -0.08 : 0)
      .animation(.snappy(duration: 0.15), value: configuration.isPressed)
  }
}
