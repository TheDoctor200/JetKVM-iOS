import Foundation

/// App-wide streaming and behavior defaults stored in UserDefaults.
@Observable
final class AppPreferences {
  static let shared = AppPreferences()

  var defaultPerformanceMode: StreamPerformanceMode {
    didSet { UserDefaults.standard.set(defaultPerformanceMode.rawValue, forKey: Keys.defaultPerformanceMode) }
  }

  /// Automatically tunes stream bitrate for cellular and iOS Low Data Mode so
  /// remote desktops stay crisp without stalling or burning mobile data.
  var adaptToMobileData: Bool {
    didSet { UserDefaults.standard.set(adaptToMobileData, forKey: Keys.adaptToMobileData) }
  }

  /// Requests 120 Hz ProMotion & lowest-latency frame delivery during Performance Mode.
  var proMotionBoost: Bool {
    didSet { UserDefaults.standard.set(proMotionBoost, forKey: Keys.proMotionBoost) }
  }

  /// Whether widgets show a small picture of each device's screen from its
  /// last session. Hidden on a locked phone either way.
  var showsScreenInWidgets: Bool {
    didSet { UserDefaults.standard.set(showsScreenInWidgets, forKey: Keys.showsScreenInWidgets) }
  }

  /// How the home screen shows saved devices: screen snapshots or an icon list.
  var libraryLayout: LibraryLayout {
    didSet { UserDefaults.standard.set(libraryLayout.rawValue, forKey: Keys.libraryLayout) }
  }

  private enum Keys {
    static let defaultPerformanceMode = "jetkvm_default_performance_mode"
    static let adaptToMobileData = "jetkvm_adapt_mobile_data"
    static let proMotionBoost = "jetkvm_promotion_boost"
    static let showsScreenInWidgets = "jetkvm_widget_screen_previews"
    static let libraryLayout = "jetkvm_library_layout"
  }

  init() {
    if let raw = UserDefaults.standard.string(forKey: Keys.defaultPerformanceMode),
       let mode = StreamPerformanceMode(rawValue: raw) {
      defaultPerformanceMode = mode
    } else {
      defaultPerformanceMode = .standard
    }

    if UserDefaults.standard.object(forKey: Keys.adaptToMobileData) != nil {
      adaptToMobileData = UserDefaults.standard.bool(forKey: Keys.adaptToMobileData)
    } else {
      adaptToMobileData = true
    }

    if UserDefaults.standard.object(forKey: Keys.proMotionBoost) != nil {
      proMotionBoost = UserDefaults.standard.bool(forKey: Keys.proMotionBoost)
    } else {
      proMotionBoost = true
    }

    if UserDefaults.standard.object(forKey: Keys.showsScreenInWidgets) != nil {
      showsScreenInWidgets = UserDefaults.standard.bool(forKey: Keys.showsScreenInWidgets)
    } else {
      showsScreenInWidgets = true
    }

    libraryLayout = UserDefaults.standard.string(forKey: Keys.libraryLayout)
      .flatMap(LibraryLayout.init(rawValue:)) ?? .snapshots
  }
}

/// The two ways to arrange saved devices on the home screen.
enum LibraryLayout: String, CaseIterable, Identifiable {
  /// Cards with the last picture of each device's screen.
  case snapshots
  /// Compact rows with each device's icon, to fit more on screen.
  case iconList

  var id: String { rawValue }

  var title: String {
    switch self {
    case .snapshots: return "Snapshots"
    case .iconList: return "Icon List"
    }
  }

  var systemImage: String {
    switch self {
    case .snapshots: return "square.grid.2x2"
    case .iconList: return "list.bullet"
    }
  }

  var detail: String {
    switch self {
    case .snapshots: return "Each device's screen from its last session"
    case .iconList: return "Compact rows that fit more devices"
    }
  }
}
