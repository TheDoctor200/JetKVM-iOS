import Foundation

/// Per-device viewing preferences: how the remote screen is rotated and fitted,
/// and how touches drive the pointer. Stored so a screen that needs rotating
/// stays rotated the next time you connect.
@Observable
final class ViewerPreferences {
  let deviceID: String

  var rotation: ScreenRotation {
    didSet { persist() }
  }
  var fitMode: VideoFitMode {
    didSet { persist() }
  }
  var pointerMode: PointerMode {
    didSet { persist() }
  }

  init(deviceID: String) {
    self.deviceID = deviceID
    let stored = ViewerPreferences.stored(for: deviceID)
    rotation = stored.rotation
    fitMode = stored.fitMode
    pointerMode = stored.pointerMode
  }

  func rotateClockwise() {
    rotation = rotation.next
  }

  func toggleFitMode() {
    fitMode = fitMode == .fit ? .fill : .fit
  }

  // MARK: - Persistence

  private struct Stored: Codable {
    var rotation: ScreenRotation = .none
    var fitMode: VideoFitMode = .fit
    var pointerMode: PointerMode = .direct
  }

  private static func key(for deviceID: String) -> String {
    "jetkvm_viewer_prefs_\(deviceID)"
  }

  private static func stored(for deviceID: String) -> Stored {
    guard let data = UserDefaults.standard.data(forKey: key(for: deviceID)),
          let decoded = try? JSONDecoder().decode(Stored.self, from: data) else { return Stored() }
    return decoded
  }

  private func persist() {
    let stored = Stored(rotation: rotation, fitMode: fitMode, pointerMode: pointerMode)
    guard let data = try? JSONEncoder().encode(stored) else { return }
    UserDefaults.standard.set(data, forKey: ViewerPreferences.key(for: deviceID))
  }
}
