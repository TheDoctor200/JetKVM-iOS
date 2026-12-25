import SwiftUI

/// Every gesture the remote screen understands, each with a looping
/// demonstration, and the choice between direct touch and trackpad.
struct GestureGuideView: View {
  @Bindable var preferences: ViewerPreferences
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    List {
      Section {
        Picker("Pointer", selection: $preferences.pointerMode) {
          ForEach(PointerMode.allCases) { mode in
            Label(mode.label, systemImage: mode.systemImage).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
      } footer: {
        Text(preferences.pointerMode == .direct
          ? "The pointer jumps to wherever you touch."
          : "Works like a Mac trackpad: move slowly to aim precisely, swipe quickly to cross the screen, and tap to click where the pointer is.")
      }

      Section("Clicking") {
        row(.tap, "Tap", "Click")
        row(.hold, "Touch and hold, then release", "Right-click")
        row(.twoFingerTap, "Tap with two fingers", "Right-click")
        row(.threeFingerTap, "Tap with three fingers", "Middle-click")
      }

      Section("Moving and Dragging") {
        row(.drag, "Drag with one finger", preferences.pointerMode == .trackpad
          ? "Move the pointer. It speeds up with your finger, like a Mac trackpad"
          : "Move the pointer")
        if preferences.pointerMode == .trackpad && !preferences.instantTrackpadClicks {
          row(.holdDrag, "Tap, then touch and drag", "Drag with the button held, to move windows and files or select text")
          row(.tap, "Double-tap", "Double-click")
        } else {
          row(.holdDrag, "Touch and hold, then drag", "Drag with the button held, to move files or select text")
        }
      }

      Section("Scrolling and Zooming") {
        row(.twoFingerScroll, "Drag with two fingers", "Scroll. Flick to keep it gliding. When zoomed in, pans the picture first, then scrolls at the edge")
        row(.pinch, "Pinch", "Zoom the picture in or out around your fingers")
      }

      Section {
        row(.threeFingerSwipe, "Swipe left or right with three fingers", desktopSwitchTitle)
        row(.threeFingerSwipeUp, "Swipe up with three fingers", shortcutTitle(.overview))
      } header: {
        Text("\(preferences.hostPlatform.label) Desktop")
      } footer: {
        Text("Swiping down with three fingers shows the desktop. Change the computer type under Input in the session menu.")
      }

      Section {
        row(.twoFingerDoubleTap, "Double-tap with two fingers", "Show or hide the toolbar")
      } header: {
        Text("Toolbar")
      } footer: {
        Text("A mouse, trackpad, or keyboard connected to this device works as usual. Keys go straight to the computer.")
      }
    }
    .tint(theme.controlTint(for: colorScheme))
  }

  private var desktopSwitchTitle: String {
    let previous = preferences.hostPlatform.shortcut(for: .previousDesktop)?.title
    let next = preferences.hostPlatform.shortcut(for: .nextDesktop)?.title
    guard let previous, let next else { return "Switch desktops" }
    return "\(previous) / \(next)"
  }

  private func shortcutTitle(_ gesture: TouchGestureShortcut) -> String {
    preferences.hostPlatform.shortcut(for: gesture)?.title ?? "—"
  }

  private func row(_ kind: GestureIllustration.Kind, _ gesture: String, _ result: String) -> some View {
    HStack(spacing: 14) {
      GestureIllustration(kind: kind, tint: theme.controlTint(for: colorScheme))
      VStack(alignment: .leading, spacing: 2) {
        Text(result)
          .font(.body.weight(.medium))
        Text(gesture)
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}
