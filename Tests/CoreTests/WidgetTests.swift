import Foundation
import Testing
@testable import JetKVMCore

struct AppDeepLinkTests {
  @Test func sessionLinkRoundTrips() {
    let link = AppDeepLink.session(deviceID: "3F2504E0-4F89-11D3-9A0C-0305E82C3301")
    #expect(link.url.absoluteString == "jetkvm://session/3F2504E0-4F89-11D3-9A0C-0305E82C3301")
    #expect(AppDeepLink(url: link.url) == link)
  }

  @Test func homeAndBareSchemeOpenTheDeviceList() {
    #expect(AppDeepLink(url: URL(string: "jetkvm://home")!) == .home)
    #expect(AppDeepLink(url: AppDeepLink.home.url) == .home)
  }

  @Test func rejectsOtherSchemesAndEmptySessions() {
    #expect(AppDeepLink(url: URL(string: "https://jetkvm.com/session/abc")!) == nil)
    #expect(AppDeepLink(url: URL(string: "jetkvm://session")!) == nil)
    #expect(AppDeepLink(url: URL(string: "jetkvm://settings")!) == nil)
  }
}

struct WidgetSnapshotTests {
  private func device(_ id: String, lastUsed: TimeInterval? = nil, status: WidgetDeviceStatus = .unknown) -> WidgetDevice {
    WidgetDevice(
      id: id, name: id, symbol: "server.rack", connectionName: "Local", connectionSymbol: "wifi",
      status: status, lastSessionAt: lastUsed.map { Date(timeIntervalSince1970: $0) }
    )
  }

  @Test func mostRecentPrefersTheOpenSession() {
    var snapshot = WidgetSnapshot(devices: [device("a", lastUsed: 200), device("b", lastUsed: 100)])
    #expect(snapshot.mostRecentDevice?.id == "a")
    snapshot.activeDeviceID = "b"
    #expect(snapshot.mostRecentDevice?.id == "b")
  }

  @Test func mostRecentFallsBackToFirstDevice() {
    let snapshot = WidgetSnapshot(devices: [device("a"), device("b")])
    #expect(snapshot.mostRecentDevice?.id == "a")
    #expect(WidgetSnapshot().mostRecentDevice == nil)
  }

  @Test func countsOnlineDevices() {
    let snapshot = WidgetSnapshot(devices: [device("a", status: .online), device("b", status: .offline), device("c", status: .online)])
    #expect(snapshot.onlineCount == 2)
  }

  @Test func snapshotSurvivesEncoding() throws {
    let original = WidgetSnapshot.placeholder
    let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(original))
    #expect(decoded == original)
  }
}
