import UIKit

/// The last picture of each device's screen, for the home screen's cards.
///
/// The pictures are the same ones the widgets show: a small JPEG saved to the
/// App Group a few seconds into a session, every couple of minutes after, and
/// when you leave. This keeps decoded copies in memory and reloads them when a
/// new one is saved.
@Observable
@MainActor
final class ScreenSnapshotCache {
  struct Snapshot {
    var image: UIImage
    var takenAt: Date
  }

  private(set) var snapshots: [String: Snapshot] = [:]

  @ObservationIgnored private var observer: NSObjectProtocol?
  @ObservationIgnored private var deviceIDs: [String] = []
  @ObservationIgnored private var loadTask: Task<Void, Never>?

  private static let didChange = Notification.Name("JetKVMScreenSnapshotsDidChange")

  init() {
    observer = NotificationCenter.default.addObserver(
      forName: Self.didChange, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.reload() }
    }
  }

  /// Tells every cache that a picture was saved or deleted.
  static func snapshotsDidChange() {
    NotificationCenter.default.post(name: didChange, object: nil)
  }

  func snapshot(for deviceID: String) -> Snapshot? { snapshots[deviceID] }

  /// Loads pictures for these devices, decoding off the main thread.
  func load(deviceIDs: [String]) {
    self.deviceIDs = deviceIDs
    reload()
  }

  private func reload() {
    let ids = deviceIDs
    loadTask?.cancel()
    loadTask = Task { [weak self] in
      let loaded = await Task.detached(priority: .utility) {
        var result: [String: Snapshot] = [:]
        for id in ids {
          guard let url = WidgetSnapshotStore.previewURL(for: id),
                let data = try? Data(contentsOf: url),
                let image = UIImage(data: data)?.preparingForDisplay() else { continue }
          let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? .now
          result[id] = Snapshot(image: image, takenAt: modified)
        }
        return result
      }.value
      guard !Task.isCancelled, let self else { return }
      self.snapshots = loaded
    }
  }
}
