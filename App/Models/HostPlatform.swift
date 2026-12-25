import Foundation

/// The operating system on the computer behind the JetKVM.
///
/// The KVM only ever sends raw key codes, so the same action ("switch desktops",
/// "close window") needs a different key combination per host. Choosing the host
/// once lets gestures and the shortcut menu send the right one.
enum HostPlatform: String, CaseIterable, Identifiable, Codable {
  case mac
  case windows
  case linux

  var id: String { rawValue }

  var label: String {
    switch self {
    case .mac: return "Mac"
    case .windows: return "Windows"
    case .linux: return "Linux"
    }
  }

  var systemImage: String {
    switch self {
    case .mac: return "apple.logo"
    case .windows: return "pc"
    case .linux: return "terminal"
    }
  }

  /// What the host calls the key the HID spec names "GUI" or "Meta".
  var metaKeyName: String {
    switch self {
    case .mac: return "Cmd"
    case .windows: return "Win"
    case .linux: return "Super"
    }
  }

  /// What the host calls the Alt key.
  var altKeyName: String {
    self == .mac ? "Option" : "Alt"
  }

  /// The modifier used for everyday editing shortcuts like copy and paste.
  var primaryModifier: HIDService.ModifierKey {
    self == .mac ? .leftMeta : .leftCtrl
  }

  /// The combination a touch gesture sends on this host, if it has one.
  func shortcut(for gesture: TouchGestureShortcut) -> RemoteShortcut? {
    let id: String
    switch gesture {
    case .previousDesktop: id = "desktop.previous"
    case .nextDesktop: id = "desktop.next"
    case .overview: id = "overview"
    case .showDesktop: id = "desktop.show"
    }
    return shortcuts.first { $0.id == id }
  }

  /// Every shortcut offered for this host, grouped for display.
  var shortcuts: [RemoteShortcut] {
    let editing = [
      RemoteShortcut("edit.copy", "Copy", "doc.on.doc", .editing, primaryModifier, .c),
      RemoteShortcut("edit.paste", "Paste", "doc.on.clipboard", .editing, primaryModifier, .v),
      RemoteShortcut("edit.cut", "Cut", "scissors", .editing, primaryModifier, .x),
      RemoteShortcut("edit.undo", "Undo", "arrow.uturn.backward", .editing, primaryModifier, .z),
      RemoteShortcut("edit.selectAll", "Select All", "selection.pin.in.out", .editing, primaryModifier, .a),
      RemoteShortcut("edit.find", "Find", "magnifyingglass", .editing, primaryModifier, .f)
    ]

    switch self {
    case .mac:
      return [
        RemoteShortcut("overview", "Mission Control", "rectangle.3.group", .desktop, .leftCtrl, .upArrow),
        RemoteShortcut("desktop.show", "Show Desktop", "menubar.dock.rectangle", .desktop, .leftMeta, .f3),
        RemoteShortcut("desktop.previous", "Move to Left Space", "arrow.left.square", .desktop, .leftCtrl, .leftArrow),
        RemoteShortcut("desktop.next", "Move to Right Space", "arrow.right.square", .desktop, .leftCtrl, .rightArrow),
        RemoteShortcut("app.switch", "Switch Apps", "square.on.square", .apps, .leftMeta, .tab),
        RemoteShortcut("app.search", "Spotlight", "magnifyingglass.circle", .apps, .leftMeta, .space),
        RemoteShortcut("window.close", "Close Window", "xmark.square", .apps, .leftMeta, .w),
        RemoteShortcut("window.minimize", "Minimize", "minus.square", .apps, .leftMeta, .m),
        RemoteShortcut("app.hide", "Hide", "eye.slash", .apps, .leftMeta, .h),
        RemoteShortcut("app.hideOthers", "Hide Others", "eye.trianglebadge.exclamationmark", .apps, [.leftMeta, .leftAlt], .h),
        RemoteShortcut("app.quit", "Quit App", "power", .apps, .leftMeta, .q),
        RemoteShortcut("app.forceQuit", "Force Quit…", "exclamationmark.octagon", .apps, [.leftMeta, .leftAlt], .escape),
        RemoteShortcut("session.lock", "Lock Screen", "lock", .session, [.leftCtrl, .leftMeta], .q),
        RemoteShortcut("session.logout", "Log Out…", "rectangle.portrait.and.arrow.right", .session, [.leftMeta, .leftShift], .q)
      ] + editing

    case .windows:
      return [
        RemoteShortcut("overview", "Task View", "rectangle.3.group", .desktop, .leftMeta, .tab),
        RemoteShortcut("desktop.show", "Show Desktop", "menubar.dock.rectangle", .desktop, .leftMeta, .d),
        RemoteShortcut("desktop.previous", "Previous Desktop", "arrow.left.square", .desktop, [.leftMeta, .leftCtrl], .leftArrow),
        RemoteShortcut("desktop.next", "Next Desktop", "arrow.right.square", .desktop, [.leftMeta, .leftCtrl], .rightArrow),
        RemoteShortcut("app.switch", "Switch Apps", "square.on.square", .apps, .leftAlt, .tab),
        RemoteShortcut("app.search", "Search", "magnifyingglass.circle", .apps, .leftMeta, .s),
        RemoteShortcut("app.run", "Run…", "play.rectangle", .apps, .leftMeta, .r),
        RemoteShortcut("app.files", "File Explorer", "folder", .apps, .leftMeta, .e),
        RemoteShortcut("window.close", "Close Window", "xmark.square", .apps, .leftAlt, .f4),
        RemoteShortcut("window.minimize", "Minimize", "minus.square", .apps, .leftMeta, .downArrow),
        RemoteShortcut("app.taskManager", "Task Manager", "chart.bar.doc.horizontal", .apps, [.leftCtrl, .leftShift], .escape),
        RemoteShortcut("session.lock", "Lock Screen", "lock", .session, .leftMeta, .l),
        RemoteShortcut("session.secure", "Ctrl+Alt+Del", "shield.lefthalf.filled", .session, [.leftCtrl, .leftAlt], .delete)
      ] + editing

    case .linux:
      return [
        RemoteShortcut("overview", "Activities", "rectangle.3.group", .desktop, .leftMeta, nil),
        RemoteShortcut("desktop.show", "Show Desktop", "menubar.dock.rectangle", .desktop, .leftMeta, .d),
        RemoteShortcut("desktop.previous", "Previous Workspace", "arrow.left.square", .desktop, [.leftCtrl, .leftAlt], .leftArrow),
        RemoteShortcut("desktop.next", "Next Workspace", "arrow.right.square", .desktop, [.leftCtrl, .leftAlt], .rightArrow),
        RemoteShortcut("app.switch", "Switch Apps", "square.on.square", .apps, .leftAlt, .tab),
        RemoteShortcut("app.run", "Run Command…", "play.rectangle", .apps, .leftAlt, .f2),
        RemoteShortcut("app.terminal", "Terminal", "terminal", .apps, [.leftCtrl, .leftAlt], .t),
        RemoteShortcut("window.close", "Close Window", "xmark.square", .apps, .leftAlt, .f4),
        RemoteShortcut("session.lock", "Lock Screen", "lock", .session, .leftMeta, .l),
        RemoteShortcut("session.secure", "Ctrl+Alt+Del", "shield.lefthalf.filled", .session, [.leftCtrl, .leftAlt], .delete)
      ] + editing
    }
  }
}

/// Multi-finger touch gestures that map to a desktop action on the host.
enum TouchGestureShortcut: Equatable {
  case previousDesktop
  case nextDesktop
  case overview
  case showDesktop
}

/// One key combination sent to the host, with a name to show for it.
struct RemoteShortcut: Identifiable, Equatable {
  enum Group: String, CaseIterable {
    case desktop = "Desktop"
    case apps = "Apps & Windows"
    case session = "Session"
    case editing = "Editing"
  }

  var id: String
  var title: String
  var systemImage: String
  var group: Group
  var modifier: HIDService.ModifierKey
  /// Nil for a shortcut that is just a modifier tapped on its own, such as the
  /// Super key opening the GNOME overview.
  var key: HIDKeyCode?

  init(
    _ id: String,
    _ title: String,
    _ systemImage: String,
    _ group: Group,
    _ modifier: HIDService.ModifierKey,
    _ key: HIDKeyCode?
  ) {
    self.id = id
    self.title = title
    self.systemImage = systemImage
    self.group = group
    self.modifier = modifier
    self.key = key
  }
}
