import Foundation

/// How the home screen arranges the saved devices: search, the All/Favorites
/// filter, sort order, favorites, and when each device was last used.
///
/// The device list itself lives in `DeviceStore`; this only decides what to
/// show and in what order, so it stays a small, testable piece of logic.
@Observable
final class DeviceLibrary {
  var searchText = ""

  var filter: LibraryFilter {
    didSet { defaults.set(filter.rawValue, forKey: Keys.filter) }
  }

  var sort: LibrarySort {
    didSet { defaults.set(sort.rawValue, forKey: Keys.sort) }
  }

  private(set) var favoriteIDs: Set<String> {
    didSet { defaults.set(Array(favoriteIDs), forKey: Keys.favorites) }
  }

  private(set) var lastUsed: [String: Date] {
    didSet { defaults.set(lastUsed.mapValues(\.timeIntervalSince1970), forKey: Keys.lastUsed) }
  }

  @ObservationIgnored private let defaults: UserDefaults

  private enum Keys {
    static let filter = "jetkvm_library_filter"
    static let sort = "jetkvm_library_sort"
    static let favorites = "jetkvm_library_favorites"
    static let lastUsed = "jetkvm_library_last_used"
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    filter = defaults.string(forKey: Keys.filter).flatMap(LibraryFilter.init(rawValue:)) ?? .all
    sort = defaults.string(forKey: Keys.sort).flatMap(LibrarySort.init(rawValue:)) ?? .recent
    favoriteIDs = Set(defaults.stringArray(forKey: Keys.favorites) ?? [])
    let stamps = defaults.dictionary(forKey: Keys.lastUsed) as? [String: Double] ?? [:]
    lastUsed = stamps.mapValues(Date.init(timeIntervalSince1970:))
  }

  // MARK: Showing

  /// The devices to show, after search and the filter, in the chosen order.
  func visibleDevices(from devices: [KVMDevice]) -> [KVMDevice] {
    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    let matching = devices.filter { device in
      if filter == .favorites, !favoriteIDs.contains(device.id) { return false }
      guard !query.isEmpty else { return true }
      return device.name.localizedCaseInsensitiveContains(query)
        || device.host.localizedCaseInsensitiveContains(query)
        || (device.cloudDeviceId?.localizedCaseInsensitiveContains(query) ?? false)
    }
    return sorted(matching)
  }

  /// Orders devices by `order`, or by the chosen sort when it's nil. Ties,
  /// and devices never used, fall back to name order.
  func sorted(_ devices: [KVMDevice], by order: LibrarySort? = nil) -> [KVMDevice] {
    let order = order ?? sort
    return devices.sorted { lhs, rhs in
      if order == .recent {
        let left = lastUsed[lhs.id] ?? .distantPast
        let right = lastUsed[rhs.id] ?? .distantPast
        if left != right { return left > right }
      }
      return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
  }

  /// Whether the list is narrowed by search or the filter, so an empty result
  /// means "nothing matches" rather than "nothing saved".
  var isNarrowed: Bool {
    filter == .favorites || !searchText.trimmingCharacters(in: .whitespaces).isEmpty
  }

  // MARK: Changing

  func isFavorite(_ device: KVMDevice) -> Bool { favoriteIDs.contains(device.id) }

  func toggleFavorite(_ device: KVMDevice) {
    if favoriteIDs.contains(device.id) {
      favoriteIDs.remove(device.id)
    } else {
      favoriteIDs.insert(device.id)
    }
  }

  func markUsed(_ device: KVMDevice, at date: Date = .now) {
    lastUsed[device.id] = date
  }

  func lastUsed(_ device: KVMDevice) -> Date? { lastUsed[device.id] }

  /// Drops what's remembered about devices that are no longer saved.
  func forget(deviceIDsNotIn devices: [KVMDevice]) {
    let kept = Set(devices.map(\.id))
    if !favoriteIDs.isSubset(of: kept) { favoriteIDs.formIntersection(kept) }
    if lastUsed.keys.contains(where: { !kept.contains($0) }) {
      lastUsed = lastUsed.filter { kept.contains($0.key) }
    }
  }
}

enum LibraryFilter: String, CaseIterable, Identifiable {
  case all
  case favorites

  var id: String { rawValue }

  var title: String {
    switch self {
    case .all: return "All"
    case .favorites: return "Favorites"
    }
  }
}

enum LibrarySort: String, CaseIterable, Identifiable {
  case recent
  case name

  var id: String { rawValue }

  var title: String {
    switch self {
    case .recent: return "Recently Used"
    case .name: return "Name"
    }
  }
}
