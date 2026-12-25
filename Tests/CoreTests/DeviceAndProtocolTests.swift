import Foundation
import Testing
@testable import JetKVMCore

@Suite("Device addressing")
struct DeviceAddressingTests {
  @Test("A local device on port 80 signals over plain WebSocket")
  func localSignalingURL() {
    let device = KVMDevice(name: "Lab", host: "192.168.1.50")
    #expect(device.signalingURL?.absoluteString == "ws://192.168.1.50/webrtc/signaling/client")
    #expect(device.baseURL?.absoluteString == "http://192.168.1.50")
  }

  @Test("A non-default port is kept in the authority")
  func customPort() {
    let device = KVMDevice(name: "Lab", host: "192.168.1.50", port: 8080)
    #expect(device.signalingURL?.absoluteString == "ws://192.168.1.50:8080/webrtc/signaling/client")
  }

  @Test("HTTPS devices use wss and drop the implied 443")
  func tlsDevice() {
    let device = KVMDevice(name: "Lab", host: "kvm.local", port: 443, useTLS: true)
    #expect(device.signalingURL?.absoluteString == "wss://kvm.local/webrtc/signaling/client")
    #expect(device.baseURL?.absoluteString == "https://kvm.local")
  }

  @Test("Bare IPv6 literals are bracketed so the URL parses")
  func ipv6Literal() {
    let device = KVMDevice(name: "Lab", host: "fd00::1", port: 8080)
    #expect(device.authority == "[fd00::1]:8080")
    #expect(device.signalingURL != nil)
  }

  @Test("Cloud devices signal through the relay with their device ID")
  func cloudSignalingURL() {
    let device = KVMDevice(
      name: "Remote", host: "", connectionType: .cloud, cloudDeviceId: "abc123"
    )
    #expect(device.signalingURL?.absoluteString
      == "wss://api.jetkvm.com/webrtc/signaling/client?id=abc123")
  }

  @Test("A cloud device with no ID has nowhere to connect")
  func cloudWithoutID() {
    let device = KVMDevice(name: "Remote", host: "", connectionType: .cloud)
    #expect(device.signalingURL == nil)
  }

  @Test("Devices saved before HTTPS support decode with TLS off")
  func decodesLegacyDevice() throws {
    let legacy = """
    {"id":"1","name":"Old","host":"10.0.0.2","port":80,"connectionType":"local"}
    """
    let device = try JSONDecoder().decode(KVMDevice.self, from: Data(legacy.utf8))
    #expect(device.useTLS == false)
    #expect(device.host == "10.0.0.2")
  }
}

@Suite("Video input state")
struct VideoInputStateTests {
  @Test("A healthy signal reports its resolution")
  func readySignal() {
    let state = VideoInputState(from: ["ready": true, "width": 1920, "height": 1080, "fps": 60.0])
    #expect(state.hasSignal)
    #expect(state.errorMessage == nil)
    #expect(state.resolutionLabel == "1920×1080 · 60 fps")
  }

  @Test("Firmware error codes become readable messages")
  func errorCodes() {
    #expect(VideoInputState(from: ["error": "no_signal"]).errorMessage == "No HDMI signal")
    #expect(VideoInputState(from: ["error": "no_lock"]).errorMessage != nil)
    #expect(VideoInputState(from: ["error": "out_of_range"]).errorMessage != nil)
  }

  @Test("An empty error string is treated as no error")
  func emptyErrorString() {
    #expect(VideoInputState(from: ["ready": true, "error": ""]).errorMessage == nil)
  }

  @Test("A ready flag with no resolution still counts as no signal")
  func readyWithoutResolution() {
    #expect(!VideoInputState(from: ["ready": true]).hasSignal)
  }

  @Test("An integer frame rate is accepted alongside a floating point one")
  func integerFrameRate() {
    let state = VideoInputState(from: ["ready": true, "width": 1280, "height": 720, "fps": 30])
    #expect(state.fps == 30)
  }
}

@Suite("Network settings round trip")
struct NetworkSettingsTests {
  @Test("Saving preserves keys the app does not expose")
  func preservesUnknownKeys() {
    var settings = NetworkSettings(
      hostname: "kvm",
      ipv4Mode: "static",
      address: "10.0.0.5",
      netmask: "255.255.255.0",
      gateway: "10.0.0.1",
      dns: ["1.1.1.1"],
      raw: ["lldp_mode": "basic", "time_sync_mode": "ntp_and_http", "hostname": "old"]
    )
    settings.hostname = "kvm"

    let value = settings.rpcValue
    #expect(value["lldp_mode"] as? String == "basic")
    #expect(value["time_sync_mode"] as? String == "ntp_and_http")
    #expect(value["hostname"] as? String == "kvm")

    let staticConfig = value["ipv4_static"] as? [String: Any]
    #expect(staticConfig?["address"] as? String == "10.0.0.5")
    #expect(staticConfig?["dns"] as? [String] == ["1.1.1.1"])
  }
}

@Suite("Label scanning")
struct OCRParsingTests {
  @Test("An IPv4 address is picked out of surrounding text")
  func findsIPAddress() {
    let details = LabelScanner.details(in: "JetKVM\nIP 192.168.4.27\nfirmware 0.4.1")
    #expect(details.ipAddress == "192.168.4.27")
  }

  @Test("A MAC address is normalised to uppercase colon form")
  func findsMACAddress() {
    let details = LabelScanner.details(in: "MAC: 3c-2a-f4-0b-1d-9e")
    #expect(details.macAddress == "3C:2A:F4:0B:1D:9E")
  }

  @Test("Version-like numbers are not mistaken for addresses")
  func ignoresNonAddresses() {
    #expect(LabelScanner.details(in: "version 1.2.3").ipAddress == nil)
    #expect(LabelScanner.details(in: "no address here").macAddress == nil)
  }

  @Test("Out-of-range octets are rejected")
  func rejectsInvalidOctets() {
    #expect(LabelScanner.details(in: "999.1.1.1").ipAddress != "999.1.1.1")
  }
}

@Suite("Local network sweep")
struct DiscoveryAddressTests {
  private func address(_ text: String) -> UInt32 {
    text.split(separator: ".").reduce(UInt32(0)) { $0 << 8 | UInt32($1)! }
  }

  @Test("A /24 sweep covers the usable hosts and skips our own address")
  func slash24() {
    let hosts = DeviceDiscovery.hostAddresses(
      address: address("192.168.1.42"),
      netmask: address("255.255.255.0"),
      limit: 512
    )
    #expect(hosts.count == 253)
    #expect(hosts.first == "192.168.1.1")
    #expect(hosts.last == "192.168.1.254")
    #expect(!hosts.contains("192.168.1.42"))
    #expect(!hosts.contains("192.168.1.0"))
    #expect(!hosts.contains("192.168.1.255"))
  }

  @Test("A large subnet is capped so the sweep stays bounded")
  func largeSubnetIsCapped() {
    let hosts = DeviceDiscovery.hostAddresses(
      address: address("10.0.0.5"),
      netmask: address("255.255.0.0"),
      limit: 128
    )
    #expect(hosts.count <= 128)
  }

  @Test("A point-to-point subnet has no hosts worth probing")
  func tinySubnet() {
    let hosts = DeviceDiscovery.hostAddresses(
      address: address("10.0.0.1"),
      netmask: address("255.255.255.252"),
      limit: 512
    )
    #expect(hosts == ["10.0.0.2"])
  }

  @Test("A /32 interface yields nothing to scan")
  func singleAddress() {
    let hosts = DeviceDiscovery.hostAddresses(
      address: address("10.0.0.1"),
      netmask: address("255.255.255.255"),
      limit: 512
    )
    #expect(hosts.isEmpty)
  }
}

@Suite("Viewer preferences")
struct ViewerPreferencesTests {
  @Test("Rotation and fit choices survive a new session for the same device")
  func persistsPerDevice() {
    let deviceID = "test-\(UUID().uuidString)"
    let preferences = ViewerPreferences(deviceID: deviceID)
    preferences.rotation = .threeQuarter
    preferences.fitMode = .fill
    preferences.pointerMode = .trackpad

    let reloaded = ViewerPreferences(deviceID: deviceID)
    #expect(reloaded.rotation == .threeQuarter)
    #expect(reloaded.fitMode == .fill)
    #expect(reloaded.pointerMode == .trackpad)

    UserDefaults.standard.removeObject(forKey: "jetkvm_viewer_prefs_\(deviceID)")
  }

  @Test("An unknown device starts with the defaults")
  func defaultsForNewDevice() {
    let preferences = ViewerPreferences(deviceID: "unseen-\(UUID().uuidString)")
    #expect(preferences.rotation == .none)
    #expect(preferences.fitMode == .fit)
    #expect(preferences.pointerMode == .direct)
  }
}

@Suite("Device icons")
struct DeviceIconTests {
  @Test("Each connection type has a sensible default symbol")
  func defaultsPerConnectionType() {
    #expect(KVMDevice(name: "a", host: "h").effectiveSymbol == "server.rack")
    #expect(KVMDevice(name: "a", host: "h", connectionType: .cloud).effectiveSymbol == "cloud.fill")
    #expect(KVMDevice(name: "a", host: "h", connectionType: .tailscale).effectiveSymbol == "lock.shield.fill")
  }

  @Test("A chosen symbol overrides the default")
  func chosenSymbolWins() {
    let device = KVMDevice(name: "a", host: "h", iconSymbol: "cpu")
    #expect(device.effectiveSymbol == "cpu")
  }

  @Test("An empty stored symbol falls back rather than drawing nothing")
  func emptySymbolFallsBack() {
    #expect(KVMDevice(name: "a", host: "h", iconSymbol: "").effectiveSymbol == "server.rack")
  }

  @Test("Icon choices survive being saved and reloaded")
  func iconRoundTrips() throws {
    let original = KVMDevice(
      name: "Rack", host: "10.0.0.5", iconSymbol: "memorychip", iconImageData: Data([1, 2, 3])
    )
    let decoded = try JSONDecoder().decode(
      KVMDevice.self, from: try JSONEncoder().encode(original)
    )
    #expect(decoded.iconSymbol == "memorychip")
    #expect(decoded.iconImageData == Data([1, 2, 3]))
  }

  @Test("Devices saved before icons existed still decode")
  func legacyDeviceDecodes() throws {
    let legacy = """
    {"id":"1","name":"Old","host":"10.0.0.2","port":80,"connectionType":"local"}
    """
    let device = try JSONDecoder().decode(KVMDevice.self, from: Data(legacy.utf8))
    #expect(device.iconSymbol == nil)
    #expect(device.iconImageData == nil)
    #expect(device.effectiveSymbol == "server.rack")
  }

  @Test("Every offered symbol is unique so the picker has no duplicates")
  func catalogueHasNoDuplicates() {
    let all = DeviceIcon.allSymbols
    #expect(Set(all).count == all.count)
    #expect(!all.isEmpty)
  }
}

@Suite("Device subtitle")
struct DeviceSubtitleTests {
  @Test("A named device shows its address")
  func namedDeviceShowsAddress() {
    let device = KVMDevice(name: "Rack KVM", host: "192.168.1.9")
    #expect(device.subtitle == "192.168.1.9")
  }

  @Test("A device named after its own address adds no second line")
  func addressNamedDeviceIsQuiet() {
    // The connection type is already a chip on the card and the name is the
    // address, so repeating either reads as a mistake.
    let device = KVMDevice(name: "192.168.1.9", host: "192.168.1.9")
    #expect(device.subtitle.isEmpty)
  }

  @Test("A non-default port is still worth showing on an address-named device")
  func nonDefaultPortStillShows() {
    let device = KVMDevice(name: "192.168.1.9", host: "192.168.1.9", port: 8080)
    #expect(device.subtitle == "Port 8080")
  }

  @Test("An HTTPS device on 443 counts as default")
  func tlsDefaultPort() {
    let device = KVMDevice(name: "kvm.local", host: "kvm.local", port: 443, useTLS: true)
    #expect(device.subtitle.isEmpty)
  }

  @Test("Cloud devices name their backend and device id")
  func cloudSubtitle() {
    let device = KVMDevice(
      name: "Remote", host: "", connectionType: .cloud, cloudDeviceId: "abcdef123456"
    )
    #expect(device.subtitle == "api.jetkvm.com · abcdef12")
  }
}
