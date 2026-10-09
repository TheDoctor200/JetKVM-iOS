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
  case amber
  case synthwave
  case nord
  case dune
  case rainbow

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
    case .amber: return "Amber"
    case .synthwave: return "Synthwave"
    case .nord: return "Nord"
    case .dune: return "Dune"
    case .rainbow: return "Rainbow"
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
    case .amber: return Color(hex: "#F0A202")
    case .synthwave: return Color(hex: "#E040FB")
    // Nord's signature frost blue is too pale to read as text on white, so
    // the deeper frost leads and the pale one becomes the secondary.
    case .nord: return Color(hex: "#5E81AC")
    case .dune: return Color(hex: "#896744")
    case .rainbow: return Color(hex: "#7953BD")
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
    case .amber: return [Color(hex: "#171100"), Color(hex: "#2A1F00")]
    case .synthwave: return [Color(hex: "#12002B"), Color(hex: "#2B0A4F")]
    case .nord: return [Color(hex: "#2E3440"), Color(hex: "#3B4252")]
    case .dune: return [Color(hex: "#1C1913"), Color(hex: "#3A2D1D")]
    case .rainbow:
      return ["#28131F", "#302116", "#282B15", "#11342A", "#142B48", "#2C1948"].map { Color(hex: $0) }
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
    case .amber: return Color(hex: "#1F1700")
    case .synthwave: return Color(hex: "#1C0838")
    case .nord: return Color(hex: "#434C5E")
    case .dune: return Color(hex: "#352C22")
    case .rainbow: return Color(hex: "#282637")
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
    case .amber: return [Color(hex: "#FFFBEB"), Color(hex: "#FEF3C7")]
    case .synthwave: return [Color(hex: "#FDF4FF"), Color(hex: "#F5E1FF")]
    case .nord: return [Color(hex: "#ECEFF4"), Color(hex: "#E5E9F0")]
    case .dune: return [Color(hex: "#FBF6EA"), Color(hex: "#E9DDC3")]
    case .rainbow:
      return ["#FFE0E9", "#FFF0D4", "#F8F3C6", "#DDF6E8", "#DCEEFD", "#EFDCF9"].map { Color(hex: $0) }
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
    case .amber: return Color(hex: "#FFFDF5")
    case .synthwave: return Color(hex: "#FFF9FF")
    case .nord: return .white
    case .dune: return Color(hex: "#FFFBF4")
    case .rainbow: return Color(hex: "#FFFCFF")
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
    case .amber: return Color(hex: "#FFD166")
    case .synthwave: return Color(hex: "#00E5FF")
    case .nord: return Color(hex: "#88C0D0")
    case .dune: return Color(hex: "#DBC29E")
    case .rainbow: return Color(hex: "#F38CBC")
    }
  }

  func controlTint(for scheme: ColorScheme) -> Color {
    let hex: String
    switch (self, scheme) {
    case (.jetkvm, .light): hex = "#1D4ED8"
    case (.graphite, .light): hex = "#5852C7"
    case (.terminal, .light): hex = "#007A45"
    case (.ocean, .light): hex = "#006C83"
    case (.sunset, .light): hex = "#A74313"
    case (.arctic, .light): hex = "#0065C7"
    case (.crimson, .light): hex = "#C81E44"
    case (.amber, .light): hex = "#8A5800"
    case (.synthwave, .light): hex = "#9E279D"
    case (.nord, .light): hex = "#476586"
    case (.dune, .light): hex = "#785737"
    case (.rainbow, .light): hex = "#6940AA"
    case (.jetkvm, _): hex = "#78B5FF"
    case (.graphite, _): hex = "#BAB4FF"
    case (.terminal, _): hex = "#55DFA0"
    case (.ocean, _): hex = "#69DCEB"
    case (.sunset, _): hex = "#FFAD7A"
    case (.arctic, _): hex = "#6CB6FF"
    case (.crimson, _): hex = "#FF8CA1"
    case (.amber, _): hex = "#F4C56B"
    case (.synthwave, _): hex = "#E7A1F4"
    case (.nord, _): hex = "#A8CDE1"
    case (.dune, _): hex = "#E5CBA5"
    case (.rainbow, _): hex = "#D0B1FF"
    }
    return Color(hex: hex)
  }

  /// A strong fill for controls whose foreground is white in both appearances.
  var prominentFill: Color { controlTint(for: .light) }

  var swatchForeground: Color {
    switch self {
    case .jetkvm, .graphite, .rainbow: return .white
    default: return Color(hex: "#10202D")
    }
  }

  var swatchColors: [Color] {
    if self == .dune {
      return ["#6D4C30", "#C09A65", "#86623D"].map { Color(hex: $0) }
    }
    guard self == .rainbow else { return [accent, accent] }
    return ["#FF527E", "#FF9B43", "#F5D857", "#46D6A1", "#4CBFFF", "#B37BFF", "#F478CF"].map { Color(hex: $0) }
  }

  var hasSheen: Bool { self == .rainbow || self == .dune }

  /// Keeps white symbols legible across the full spectrum.
  var prominentGradient: LinearGradient {
    let colors: [Color]
    switch self {
    case .rainbow:
      colors = ["#A52D57", "#985014", "#546C18", "#176D5B", "#275CA2", "#773AAD"].map { Color(hex: $0) }
    case .dune:
      colors = ["#65472D", "#82603C", "#65472D"].map { Color(hex: $0) }
    default:
      colors = [prominentFill, prominentFill]
    }
    return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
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
  private(set) var rainbowUnlocked = false {
    didSet { UserDefaults.standard.set(rainbowUnlocked, forKey: "jetkvm_rainbow_unlocked") }
  }
  var current: AppTheme = .jetkvm {
    didSet { UserDefaults.standard.set(current.rawValue, forKey: "jetkvm_theme") }
  }
  var colorMode: AppColorMode = .system {
    didSet { UserDefaults.standard.set(colorMode.rawValue, forKey: "jetkvm_color_mode") }
  }

  init() {
    rainbowUnlocked = UserDefaults.standard.bool(forKey: "jetkvm_rainbow_unlocked")
    if let raw = UserDefaults.standard.string(forKey: "jetkvm_theme"),
       let t = AppTheme(rawValue: raw) {
      current = t
      if t == .rainbow { rainbowUnlocked = true }
    }
    if let raw = UserDefaults.standard.string(forKey: "jetkvm_color_mode"),
       let m = AppColorMode(rawValue: raw) { colorMode = m }
  }

  var isDefault: Bool { current == .jetkvm && colorMode == .system }

  var availableThemes: [AppTheme] {
    AppTheme.allCases.filter { $0 != .rainbow || rainbowUnlocked }
  }

  func unlockRainbow() {
    rainbowUnlocked = true
    current = .rainbow
  }

  func resetToDefaults() {
    current = .jetkvm
    colorMode = .system
  }
}

extension EnvironmentValues {
  @Entry var theme: AppTheme = .jetkvm
  @Entry var colorMode: AppColorMode = .system
}
