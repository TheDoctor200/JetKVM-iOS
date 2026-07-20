import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
  case graphite
  case terminal
  case ocean
  case sunset
  case arctic
  case crimson

  var id: String { rawValue }

  var displayName: String {
    switch self {
    case .graphite: return "Graphite"
    case .terminal: return "Terminal"
    case .ocean: return "Ocean"
    case .sunset: return "Sunset"
    case .arctic: return "Arctic"
    case .crimson: return "Crimson"
    }
  }

  var accent: Color {
    switch self {
    case .graphite: return Color(hex: "#6C6CFF")
    case .terminal: return Color(hex: "#00FF94")
    case .ocean: return Color(hex: "#00C8E0")
    case .sunset: return Color(hex: "#FF6B35")
    case .arctic: return Color(hex: "#5AC8FA")
    case .crimson: return Color(hex: "#FF3B5C")
    }
  }

  var gradientColors: [Color] {
    switch self {
    case .graphite: return [Color(hex: "#1C1C2E"), Color(hex: "#2D2D44")]
    case .terminal: return [Color(hex: "#001A0D"), Color(hex: "#003320")]
    case .ocean: return [Color(hex: "#001E30"), Color(hex: "#003654")]
    case .sunset: return [Color(hex: "#1A0A00"), Color(hex: "#2E1500")]
    case .arctic: return [Color(hex: "#001830"), Color(hex: "#003060")]
    case .crimson: return [Color(hex: "#1A0010"), Color(hex: "#2E001E")]
    }
  }

  var cardBackground: Color {
    switch self {
    case .graphite: return Color(hex: "#252538")
    case .terminal: return Color(hex: "#001A0D")
    case .ocean: return Color(hex: "#00263A")
    case .sunset: return Color(hex: "#1E0E00")
    case .arctic: return Color(hex: "#001E3C")
    case .crimson: return Color(hex: "#200015")
    }
  }

  var secondaryAccent: Color {
    switch self {
    case .graphite: return Color(hex: "#A78BFA")
    case .terminal: return Color(hex: "#00D4FF")
    case .ocean: return Color(hex: "#34DBFF")
    case .sunset: return Color(hex: "#FFB347")
    case .arctic: return Color(hex: "#86EFAC")
    case .crimson: return Color(hex: "#FF8FA3")
    }
  }

  var isDark: Bool {
    switch self {
    case .arctic: return false
    default: return true
    }
  }

  var preferredColorScheme: ColorScheme {
    isDark ? .dark : .light
  }
}

extension Color {
  init(hex: String) {
    let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    var int: UInt64 = 0
    Scanner(string: hex).scanHexInt64(&int)
    let r = Double((int >> 16) & 0xFF) / 255
    let g = Double((int >> 8) & 0xFF) / 255
    let b = Double(int & 0xFF) / 255
    self.init(red: r, green: g, blue: b)
  }
}

@Observable
class ThemeStore {
  var current: AppTheme = .graphite {
    didSet {
      UserDefaults.standard.set(current.rawValue, forKey: "jetkvm_theme")
    }
  }

  init() {
    if let raw = UserDefaults.standard.string(forKey: "jetkvm_theme"),
       let theme = AppTheme(rawValue: raw) {
      current = theme
    }
  }
}

extension EnvironmentValues {
  @Entry var theme: AppTheme = .graphite
}
