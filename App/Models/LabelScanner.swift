import Foundation

struct OCRDetails: Equatable {
  var ipAddress: String?
  var macAddress: String?
}

/// Pulls an IP or MAC address out of text recognised from a photo.
enum LabelScanner {
  static func details(in text: String) -> OCRDetails {
    OCRDetails(
      ipAddress: firstMatch(ipPattern, in: text),
      macAddress: firstMatch(macPattern, in: text)?
        .replacingOccurrences(of: "-", with: ":")
        .uppercased()
    )
  }

  private static let ipPattern =
    #"\b(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?:\.(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}\b"#
  private static let macPattern = #"\b(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b"#

  private static func firstMatch(_ pattern: String, in text: String) -> String? {
    guard let expression = try? NSRegularExpression(pattern: pattern) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    guard let match = expression.firstMatch(in: text, range: range),
          let matchRange = Range(match.range, in: text) else { return nil }
    return String(text[matchRange])
  }
}
