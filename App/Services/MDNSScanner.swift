import Foundation
import Network

@Observable
class MDNSScanner {
  var discoveredDevices: [KVMDevice] = []
  var isScanning = false

  private var browser: NWBrowser?
  private var connections: [NWConnection] = []

  func startScan() {
    guard !isScanning else { return }
    isScanning = true
    discoveredDevices = []

    let params = NWParameters()
    params.includePeerToPeer = true

    browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_jetkvm._tcp", domain: nil), using: params)
    browser?.stateUpdateHandler = { [weak self] state in
      switch state {
      case .failed:
        DispatchQueue.main.async { self?.isScanning = false }
      default:
        break
      }
    }
    browser?.browseResultsChangedHandler = { [weak self] results, _ in
      self?.handleResults(results)
    }
    browser?.start(queue: .main)

    // Stop scan after 10 seconds
    Task {
      try? await Task.sleep(nanoseconds: 10_000_000_000)
      await MainActor.run { self.stopScan() }
    }
  }

  func stopScan() {
    browser?.cancel()
    browser = nil
    isScanning = false
  }

  private func handleResults(_ results: Set<NWBrowser.Result>) {
    var devices: [KVMDevice] = []
    for result in results {
      if case .service(let name, _, _, _) = result.endpoint {
        let host = resolveHost(from: result)
        let port = resolvePort(from: result)
        let device = KVMDevice(
          name: name,
          host: host ?? name,
          port: port ?? 80,
          connectionType: .local
        )
        devices.append(device)
      }
    }
    discoveredDevices = devices
  }

  private func resolveHost(from result: NWBrowser.Result) -> String? {
    if case .service(let name, let type_, let domain, _) = result.endpoint {
      return "\(name).\(type_)\(domain)"
    }
    return nil
  }

  private func resolvePort(from result: NWBrowser.Result) -> Int? {
    if case .service = result.endpoint {
      if case .bonjour(let record) = result.metadata,
         let portStr = record.dictionary["port"],
         let port = Int(portStr) {
        return port
      }
    }
    return nil
  }
}
