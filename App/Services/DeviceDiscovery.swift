import Foundation

struct DiscoveredDevice: Identifiable, Hashable {
  var host: String
  var isSetup: Bool
  var id: String { host }
}

/// Finds JetKVM devices on the local network.
///
/// JetKVM's firmware answers mDNS queries for its own hostname but does not publish a
/// Bonjour service record, so a `NWBrowser` search finds nothing. Instead this probes
/// the well-known `jetkvm.local` hostname and then sweeps the phone's own IPv4 subnet
/// for hosts that answer `GET /device/status` with JetKVM's status payload.
@Observable
@MainActor
final class DeviceDiscovery {
  private(set) var results: [DiscoveredDevice] = []
  private(set) var isScanning = false
  private(set) var progress: Double = 0

  private var scanTask: Task<Void, Never>?

  /// Upper bound on how many addresses a single sweep probes.
  static let maxHostsToProbe = 512

  func start() {
    guard !isScanning else { return }
    isScanning = true
    progress = 0
    results = []

    scanTask = Task { [weak self] in
      guard let self else { return }
      var candidates = ["jetkvm.local"]
      candidates.append(contentsOf: Self.subnetAddresses(limit: Self.maxHostsToProbe))

      let total = max(candidates.count, 1)
      var completed = 0

      await withTaskGroup(of: DiscoveredDevice?.self) { group in
        var iterator = candidates.makeIterator()
        var inFlight = 0
        let maxConcurrent = 24

        while inFlight < maxConcurrent, let host = iterator.next() {
          group.addTask { await Self.probe(host: host) }
          inFlight += 1
        }

        while let found = await group.next() {
          inFlight -= 1
          completed += 1
          self.progress = Double(completed) / Double(total)
          if let found, !self.results.contains(where: { $0.host == found.host }) {
            self.results.append(found)
          }
          if Task.isCancelled { break }
          if let host = iterator.next() {
            group.addTask { await Self.probe(host: host) }
            inFlight += 1
          }
        }
        group.cancelAll()
      }

      self.progress = 1
      self.isScanning = false
    }
  }

  func stop() {
    scanTask?.cancel()
    scanTask = nil
    isScanning = false
  }

  // MARK: - Probing

  /// A JetKVM answers `/device/status` with a small JSON body containing `isSetup`.
  nonisolated static func probe(host: String, port: Int = 80, timeout: TimeInterval = 1.5) async -> DiscoveredDevice? {
    guard let url = URL(string: "http://\(host):\(port)/device/status") else { return nil }
    var request = URLRequest(url: url)
    request.timeoutInterval = timeout
    request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = timeout
    configuration.timeoutIntervalForResource = timeout
    configuration.waitsForConnectivity = false
    let session = URLSession(configuration: configuration)

    guard let (data, response) = try? await session.data(for: request),
          let http = response as? HTTPURLResponse,
          (200...299).contains(http.statusCode),
          let status = try? JSONDecoder().decode(DeviceStatus.self, from: data)
    else { return nil }

    return DiscoveredDevice(host: host, isSetup: status.isSetup)
  }

  // MARK: - Subnet enumeration

  /// IPv4 addresses in the same subnet as this device's Wi-Fi interface, excluding
  /// the network, broadcast, and our own address.
  nonisolated static func subnetAddresses(limit: Int) -> [String] {
    guard let (address, mask) = primaryIPv4Interface() else { return [] }
    return hostAddresses(address: address, netmask: mask, limit: limit)
  }

  /// Pure helper so the address math can be exercised in tests.
  nonisolated static func hostAddresses(address: UInt32, netmask: UInt32, limit: Int) -> [String] {
    let hostBits = (~netmask).nonzeroBitCount
    guard hostBits >= 2 else { return [] }

    let network = address & netmask
    let broadcast = network | ~netmask
    let count = min(UInt32(limit), broadcast &- network &- 1)
    guard count > 0 else { return [] }

    var addresses: [String] = []
    addresses.reserveCapacity(Int(count))
    var current = network &+ 1
    while current < broadcast, addresses.count < Int(count) {
      if current != address {
        addresses.append(format(current))
      }
      current &+= 1
    }
    return addresses
  }

  nonisolated static func format(_ value: UInt32) -> String {
    "\((value >> 24) & 0xFF).\((value >> 16) & 0xFF).\((value >> 8) & 0xFF).\(value & 0xFF)"
  }

  private nonisolated static func primaryIPv4Interface() -> (address: UInt32, netmask: UInt32)? {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0, let first = head else { return nil }
    defer { freeifaddrs(head) }

    var fallback: (UInt32, UInt32)?
    for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
      let flags = Int32(pointer.pointee.ifa_flags)
      guard flags & IFF_UP == IFF_UP, flags & IFF_LOOPBACK == 0 else { continue }
      guard let addr = pointer.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
            let maskAddr = pointer.pointee.ifa_netmask else { continue }

      let address = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
        UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
      }
      let mask = maskAddr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
        UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
      }

      let name = String(cString: pointer.pointee.ifa_name)
      if name == "en0" { return (address, mask) }
      if fallback == nil { fallback = (address, mask) }
    }
    return fallback
  }
}
