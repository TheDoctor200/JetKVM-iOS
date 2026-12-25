import Foundation
import Testing
@testable import JetKVMCore

@Suite("Cloud provider")
struct CloudProviderTests {
  @Test("JetKVM's own cloud points at the published hosts")
  func builtInProvider() {
    #expect(CloudProvider.jetkvm.apiURL == "https://api.jetkvm.com")
    #expect(CloudProvider.jetkvm.appURL == "https://app.jetkvm.com")
    #expect(CloudProvider.jetkvm.isBuiltIn)
  }

  @Test("The signaling URL carries the device id and switches to wss")
  func signalingURL() {
    let url = CloudProvider.jetkvm.signalingURL(deviceID: "abc123")
    #expect(url?.absoluteString == "wss://api.jetkvm.com/webrtc/signaling/client?id=abc123")
  }

  @Test("A self-hosted cloud on plain HTTP signals over ws")
  func selfHostedOverHTTP() {
    let provider = CloudProvider(
      id: "lab", name: "Lab", apiURL: "http://kvm-cloud.lan:3000", appURL: "http://kvm-cloud.lan:5173"
    )
    #expect(provider.signalingURL(deviceID: "d1")?.absoluteString
      == "ws://kvm-cloud.lan:3000/webrtc/signaling/client?id=d1")
    #expect(provider.endpoint("/devices")?.absoluteString == "http://kvm-cloud.lan:3000/devices")
    #expect(!provider.isBuiltIn)
  }

  @Test("Sign-in returns to the web app's device list")
  func signInReturn() {
    #expect(CloudProvider.jetkvm.signInReturnURL == "https://app.jetkvm.com/devices")
    #expect(CloudProvider.jetkvm.googleSignInURL?.absoluteString == "https://api.jetkvm.com/oidc/google")
  }

  @Test("Nonsense URLs are rejected before they reach the network")
  func validation() {
    #expect(CloudProvider(id: "x", name: "x", apiURL: "not a url", appURL: "https://a.com").isValid == false)
    #expect(CloudProvider(id: "x", name: "x", apiURL: "ftp://a.com", appURL: "https://a.com").isValid == false)
    #expect(CloudProvider(id: "x", name: "x", apiURL: "https://a.com", appURL: "https://b.com").isValid)
  }
}

@Suite("Cloud ICE configuration")
struct ICEServerTests {
  @Test("The relay response is read into usable servers")
  func parsesRelayCredentials() {
    let json: [String: Any] = [
      "iceServers": [
        "urls": ["stun:stun.cloudflare.com:3478", "turn:turn.cloudflare.com:3478?transport=udp"],
        "username": "user-token",
        "credential": "secret"
      ]
    ]
    let servers = ICEServerConfig.parse(json)
    #expect(servers.count == 1)
    #expect(servers.first?.urls.count == 2)
    #expect(servers.first?.username == "user-token")
    #expect(servers.first?.credential == "secret")
  }

  @Test("A single url string is accepted as well as an array")
  func parsesSingleURL() {
    let servers = ICEServerConfig.parse(["iceServers": ["urls": "stun:stun.l.google.com:19302"]])
    #expect(servers.first?.urls == ["stun:stun.l.google.com:19302"])
  }

  @Test("An array of servers is supported")
  func parsesServerArray() {
    let json: [String: Any] = [
      "iceServers": [
        ["urls": "stun:a.example:3478"],
        ["urls": ["turn:b.example:3478"], "username": "u", "credential": "c"]
      ]
    ]
    #expect(ICEServerConfig.parse(json).count == 2)
  }

  @Test("A response with no servers yields none rather than a broken entry")
  func parsesEmpty() {
    #expect(ICEServerConfig.parse([:]).isEmpty)
    #expect(ICEServerConfig.parse(["iceServers": ["urls": []]]).isEmpty)
  }

  @Test("The STUN fallback is available when the cloud issues no relay")
  func fallbackExists() {
    #expect(!ICEServerConfig.publicSTUN.urls.isEmpty)
  }
}

@Suite("Cloud device list")
struct CloudDeviceTests {
  @Test("Devices are read with their online state")
  func parsesDevices() {
    let json: [String: Any] = [
      "devices": [
        ["id": "dev-1", "name": "Rack KVM", "online": true, "version": "0.4.7"],
        ["id": "dev-2", "name": "Spare", "online": false, "lastSeen": "2026-09-20T10:11:12.000Z"]
      ]
    ]
    let devices = CloudDevice.parseList(json)
    #expect(devices.count == 2)
    #expect(devices[0].name == "Rack KVM")
    #expect(devices[0].online)
    #expect(devices[0].version == "0.4.7")
    #expect(devices[1].online == false)
    #expect(devices[1].lastSeen != nil)
  }

  @Test("An unnamed device falls back to its id rather than showing blank")
  func unnamedDevice() {
    let devices = CloudDevice.parseList(["devices": [["id": "dev-3", "name": ""]]])
    #expect(devices.first?.name == "dev-3")
  }

  @Test("Entries without an id are skipped")
  func skipsInvalidEntries() {
    #expect(CloudDevice.parseList(["devices": [["name": "orphan"]]]).isEmpty)
    #expect(CloudDevice.parseList([:]).isEmpty)
  }
}

@Suite("Cloud device addressing")
struct CloudDeviceAddressingTests {
  @Test("A device adopted by a self-hosted cloud signals against that cloud")
  func selfHostedDevice() {
    let device = KVMDevice(
      name: "Lab",
      host: "kvm-cloud.lan",
      port: 443,
      connectionType: .cloud,
      cloudDeviceId: "dev-9",
      cloudAPIURL: "https://kvm-cloud.lan",
      cloudAppURL: "https://kvm-app.lan"
    )
    #expect(device.cloudProvider.apiURL == "https://kvm-cloud.lan")
    #expect(device.signalingURL?.absoluteString
      == "wss://kvm-cloud.lan/webrtc/signaling/client?id=dev-9")
  }

  @Test("A cloud device saved before self-hosting support still uses JetKVM Cloud")
  func legacyCloudDevice() throws {
    let legacy = """
    {"id":"1","name":"Old","host":"","port":443,"connectionType":"cloud","cloudDeviceId":"dev-0"}
    """
    let device = try JSONDecoder().decode(KVMDevice.self, from: Data(legacy.utf8))
    #expect(device.cloudProvider.id == CloudProvider.jetkvmID)
    #expect(device.signalingURL?.absoluteString
      == "wss://api.jetkvm.com/webrtc/signaling/client?id=dev-0")
  }
}
