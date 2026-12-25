import Foundation
import Testing
@testable import JetKVMCore

/// A throwaway defaults suite per test, so nothing touches the real settings.
private func makeDefaults() -> UserDefaults {
  let name = "jetkvm.tests.\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: name)!
  defaults.removePersistentDomain(forName: name)
  return defaults
}

private let office = KVMDevice(id: "a", name: "Office PC", host: "192.168.1.20")
private let nas = KVMDevice(id: "b", name: "nas", host: "10.0.0.5")
private let lab = KVMDevice(id: "c", name: "Lab Server", host: "lab.local")

struct DeviceLibraryTests {
  @Test func searchMatchesNameOrAddress() {
    let library = DeviceLibrary(defaults: makeDefaults())
    library.sort = .name
    library.searchText = "lab"
    #expect(library.visibleDevices(from: [office, nas, lab]).map(\.id) == ["c"])
    library.searchText = "10.0"
    #expect(library.visibleDevices(from: [office, nas, lab]).map(\.id) == ["b"])
    library.searchText = "  "
    #expect(library.visibleDevices(from: [office, nas, lab]).count == 3)
  }

  @Test func favoritesFilterAndPersistence() {
    let defaults = makeDefaults()
    let library = DeviceLibrary(defaults: defaults)
    library.toggleFavorite(nas)
    library.filter = .favorites
    #expect(library.visibleDevices(from: [office, nas, lab]).map(\.id) == ["b"])
    #expect(library.isNarrowed)

    let reopened = DeviceLibrary(defaults: defaults)
    #expect(reopened.filter == .favorites)
    #expect(reopened.isFavorite(nas))
    reopened.toggleFavorite(nas)
    #expect(!reopened.isFavorite(nas))
  }

  @Test func recentSortPutsLastUsedFirstThenNames() {
    let library = DeviceLibrary(defaults: makeDefaults())
    library.sort = .recent
    library.markUsed(office, at: Date(timeIntervalSince1970: 100))
    library.markUsed(lab, at: Date(timeIntervalSince1970: 200))
    #expect(library.visibleDevices(from: [office, nas, lab]).map(\.id) == ["c", "a", "b"])
    #expect(library.sorted([office, nas, lab], by: .name).map(\.id) == ["c", "b", "a"])
    // Asking for an order doesn't change the chosen one.
    #expect(library.sort == .recent)
  }

  @Test func forgetsDevicesThatWereRemoved() {
    let library = DeviceLibrary(defaults: makeDefaults())
    library.toggleFavorite(office)
    library.markUsed(office)
    library.forget(deviceIDsNotIn: [nas])
    #expect(!library.isFavorite(office))
    #expect(library.lastUsed(office) == nil)
  }
}

struct QuickConnectTests {
  @Test func parsesAddressesWithAndWithoutPorts() {
    let plain = KVMDevice.quickConnect(address: " 192.168.1.20 ")
    #expect(plain?.host == "192.168.1.20")
    #expect(plain?.port == 80)
    #expect(plain?.isQuickConnect == true)

    let withPort = KVMDevice.quickConnect(address: "jetkvm.local:8080")
    #expect(withPort?.host == "jetkvm.local")
    #expect(withPort?.port == 8080)

    let secure = KVMDevice.quickConnect(address: "https://kvm.example.com")
    #expect(secure?.useTLS == true)
    #expect(secure?.port == 443)
  }

  @Test func rejectsEmptyOrBrokenAddresses() {
    #expect(KVMDevice.quickConnect(address: "") == nil)
    #expect(KVMDevice.quickConnect(address: "two words") == nil)
    #expect(KVMDevice(name: "Saved", host: "1.2.3.4").isQuickConnect == false)
  }
}

struct ConnectModeTests {
  @Test func oneTimeModesDoNotChangeSavedOptions() {
    let id = "connect-mode-\(UUID().uuidString)"
    defer { UserDefaults.standard.removeObject(forKey: "jetkvm_viewer_prefs_\(id)") }

    let first = ViewerPreferences(deviceID: id)
    first.performanceMode = .standard
    first.isObserveOnly = false

    let observing = ViewerPreferences(deviceID: id)
    observing.apply(.observe)
    #expect(observing.isObserveOnly)
    observing.apply(.ultraPerformance)
    #expect(observing.performanceMode == .ultra)
    // Other changes during the session are still saved.
    observing.rotateClockwise()

    let next = ViewerPreferences(deviceID: id)
    #expect(!next.isObserveOnly)
    #expect(next.performanceMode == .standard)
    #expect(next.rotation == observing.rotation)
  }

  @Test func changingAModeYourselfIsSaved() {
    let id = "connect-mode-\(UUID().uuidString)"
    defer { UserDefaults.standard.removeObject(forKey: "jetkvm_viewer_prefs_\(id)") }

    let session = ViewerPreferences(deviceID: id)
    session.apply(.observe)
    session.isObserveOnly = true  // turned on again by hand: now it sticks
    #expect(ViewerPreferences(deviceID: id).isObserveOnly)
  }
}
