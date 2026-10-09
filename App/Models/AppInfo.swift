import UIKit

/// Facts about this build of the app and the hardware it is running on, read
/// from the bundle at runtime so they can never drift from what was shipped.
@MainActor
enum AppInfo {
  static var name: String {
    string(for: "CFBundleDisplayName") ?? string(for: "CFBundleName") ?? "JetKVM"
  }

  static var version: String { string(for: "CFBundleShortVersionString") ?? "—" }
  static var build: String { string(for: "CFBundleVersion") ?? "—" }

  /// "1.0 (1)" — the form App Store Connect and TestFlight use.
  static var versionAndBuild: String { "\(version) (\(build))" }

  /// "iOS 27.0", or "iPadOS 27.0" on an iPad.
  static var operatingSystem: String {
    "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
  }

  /// Hardware identifier such as "iPhone18,1". More useful in a bug report than
  /// the marketing name, which `UIDevice` only ever reports as "iPhone".
  static var deviceModel: String {
    if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
      return "\(simulated) (Simulator)"
    }
    var info = utsname()
    uname(&info)
    return withUnsafeBytes(of: &info.machine) { buffer in
      String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
    }
  }

  /// Plain-text block to paste into a bug report.
  static func supportSummary(appending details: [String] = []) -> String {
    (["\(name) \(versionAndBuild)", operatingSystem, deviceModel] + details)
      .joined(separator: "\n")
  }

  private static func string(for key: String) -> String? {
    Bundle.main.object(forInfoDictionaryKey: key) as? String
  }
}

/// Outside resources offered in Settings.
enum AppLink: String, CaseIterable, Identifiable {
  case website
  case documentation
  case sourceCode

  var id: String { rawValue }

  var title: String {
    switch self {
    case .website: return "JetKVM Website"
    case .documentation: return "Documentation"
    case .sourceCode: return "Firmware on GitHub"
    }
  }

  var systemImage: String {
    switch self {
    case .website: return "globe"
    case .documentation: return "book.fill"
    case .sourceCode: return "chevron.left.forwardslash.chevron.right"
    }
  }

  var url: URL {
    switch self {
    case .website: return URL(string: "https://jetkvm.com")!
    case .documentation: return URL(string: "https://jetkvm.com/docs")!
    case .sourceCode: return URL(string: "https://github.com/jetkvm/kvm")!
    }
  }
}
