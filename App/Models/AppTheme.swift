import SwiftUI

enum AppColorMode: String, CaseIterable, Identifiable {
  case system, dark, light
  var id: String { rawValue }
  var displayName: String {
    switch self { case .system: return "System"; case .dark: return "Dark"; case .light: return "Light" }
  }
  var systemImage: String {
    switch self { case .system: return "circle.lefthalf.filled"; case .dark: return "moon.fill"; case .light: return "sun.max.fill" }
  }
  var colorScheme: ColorScheme? {
    switch self { case .system: return nil; case .dark: return .dark; case .light: return .light }
  }
}

enum AppTheme: String, CaseIterable, Identifiable {
  case jetkvm
  case graphite
  case terminal
  case ocean
  case sunset
  case arctic
  case crimson

  var id: String { rawValue }

  var displayName: String {
    switch self {
    case .jetkvm: return "JetKVM"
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
    case .jetkvm: return Color(hex: "#1D4ED8")
    case .graphite: return Color(hex: "#6C6CFF")
    case .terminal: return Color(hex: "#00C875")
    case .ocean: return Color(hex: "#00C8E0")
    case .sunset: return Color(hex: "#FF6B35")
    case .arctic: return Color(hex: "#0A84FF")
    case .crimson: return Color(hex: "#FF3B5C")
    }
  }

  // Dark mode colors
  var darkGradient: [Color] {
    switch self {
    case .jetkvm: return [Color(hex: "#0A1628"), Color(hex: "#0F2347")]
    case .graphite: return [Color(hex: "#1C1C2E"), Color(hex: "#2D2D44")]
    case .terminal: return [Color(hex: "#001A0D"), Color(hex: "#003320")]
    case .ocean: return [Color(hex: "#001E30"), Color(hex: "#003654")]
    case .sunset: return [Color(hex: "#1A0A00"), Color(hex: "#2E1500")]
    case .arctic: return [Color(hex: "#001830"), Color(hex: "#003060")]
    case .crimson: return [Color(hex: "#1A0010"), Color(hex: "#2E001E")]
    }
  }

  var darkCardBackground: Color {
    switch self {
    case .jetkvm: return Color(hex: "#0E1E3A")
    case .graphite: return Color(hex: "#252538")
    case .terminal: return Color(hex: "#001A0D")
    case .ocean: return Color(hex: "#00263A")
    case .sunset: return Color(hex: "#1E0E00")
    case .arctic: return Color(hex: "#001E3C")
    case .crimson: return Color(hex: "#200015")
    }
  }

  // Light mode colors
  var lightGradient: [Color] {
    switch self {
    case .jetkvm: return [Color(hex: "#EEF2FF"), Color(hex: "#DBEAFE")]
    case .graphite: return [Color(hex: "#F3F4F6"), Color(hex: "#E5E7EB")]
    case .terminal: return [Color(hex: "#ECFDF5"), Color(hex: "#D1FAE5")]
    case .ocean: return [Color(hex: "#ECFEFF"), Color(hex: "#CFFAFE")]
    case .sunset: return [Color(hex: "#FFF7ED"), Color(hex: "#FFEDD5")]
    case .arctic: return [Color(hex: "#EFF6FF"), Color(hex: "#DBEAFE")]
    case .crimson: return [Color(hex: "#FFF1F2"), Color(hex: "#FFE4E6")]
    }
  }

  var lightCardBackground: Color {
    switch self {
    case .jetkvm: return .white
    case .graphite: return .white
    case .terminal: return Color(hex: "#F0FFF8")
    case .ocean: return Color(hex: "#F0FEFF")
    case .sunset: return Color(hex: "#FFFAF5")
    case .arctic: return .white
    case .crimson: return Color(hex: "#FFF5F7")
    }
  }

  var secondaryAccent: Color {
    switch self {
    case .jetkvm: return Color(hex: "#60A5FA")
    case .graphite: return Color(hex: "#A78BFA")
    case .terminal: return Color(hex: "#34D399")
    case .ocean: return Color(hex: "#34DBFF")
    case .sunset: return Color(hex: "#FFB347")
    case .arctic: return Color(hex: "#38BDF8")
    case .crimson: return Color(hex: "#FF8FA3")
    }
  }

  func gradientColors(for mode: ColorScheme) -> [Color] {
    mode == .dark ? darkGradient : lightGradient
  }

  func cardBackground(for mode: ColorScheme) -> Color {
    mode == .dark ? darkCardBackground : lightCardBackground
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
  var current: AppTheme = .jetkvm {
    didSet { UserDefaults.standard.set(current.rawValue, forKey: "jetkvm_theme") }
  }
  var colorMode: AppColorMode = .system {
    didSet { UserDefaults.standard.set(colorMode.rawValue, forKey: "jetkvm_color_mode") }
  }

  init() {
    if let raw = UserDefaults.standard.string(forKey: "jetkvm_theme"),
       let t = AppTheme(rawValue: raw) { current = t }
    if let raw = UserDefaults.standard.string(forKey: "jetkvm_color_mode"),
       let m = AppColorMode(rawValue: raw) { colorMode = m }
  }
}

extension EnvironmentValues {
  @Entry var theme: AppTheme = .jetkvm
  @Entry var colorMode: AppColorMode = .system
}
