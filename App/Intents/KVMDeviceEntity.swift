import AppIntents

/// A saved JetKVM, as Siri, Shortcuts, and Spotlight see it.
struct KVMDeviceEntity: AppEntity {
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Device"
  static let defaultQuery = KVMDeviceQuery()

  var id: String
  var name: String
  var address: String
  var symbol: String

  init(device: KVMDevice) {
    id = device.id
    name = device.name
    address = device.isCloud ? device.subtitle : device.authority
    symbol = device.effectiveSymbol
  }

  var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(
      title: "\(name)",
      subtitle: address.isEmpty || address == name ? nil : "\(address)",
      image: .init(systemName: symbol)
    )
  }
}

/// Finds saved devices by ID or by name or address.
struct KVMDeviceQuery: EntityStringQuery {
  func entities(for identifiers: [String]) async throws -> [KVMDeviceEntity] {
    let devices = Self.savedDevices()
    return identifiers.compactMap { id in
      devices.first { $0.id == id }.map(KVMDeviceEntity.init(device:))
    }
  }

  func entities(matching string: String) async throws -> [KVMDeviceEntity] {
    Self.savedDevices()
      .filter {
        $0.name.localizedCaseInsensitiveContains(string)
          || $0.host.localizedCaseInsensitiveContains(string)
      }
      .map(KVMDeviceEntity.init(device:))
  }

  func suggestedEntities() async throws -> [KVMDeviceEntity] {
    DeviceLibrary().sorted(Self.savedDevices(), by: .recent).map(KVMDeviceEntity.init(device:))
  }

  private static func savedDevices() -> [KVMDevice] {
    DeviceStore().devices
  }
}
