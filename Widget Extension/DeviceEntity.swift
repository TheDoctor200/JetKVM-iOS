import AppIntents
import WidgetKit

/// A saved JetKVM, as the widget's Edit Widget menu lists it.
struct DeviceEntity: AppEntity {
  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Device"
  static var defaultQuery = DeviceEntityQuery()

  var id: String
  var name: String
  var symbol: String

  var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(title: "\(name)", image: .init(systemName: symbol))
  }

  init(_ device: WidgetDevice) {
    id = device.id
    name = device.name
    symbol = device.symbol
  }
}

struct DeviceEntityQuery: EntityQuery {
  func entities(for identifiers: [DeviceEntity.ID]) async throws -> [DeviceEntity] {
    let devices = WidgetSnapshotStore.load().devices
    return identifiers.compactMap { id in devices.first { $0.id == id }.map(DeviceEntity.init) }
  }

  func suggestedEntities() async throws -> [DeviceEntity] {
    WidgetSnapshotStore.load().devices.map(DeviceEntity.init)
  }
}

/// Which device a Device widget shows. Left empty, it follows the device
/// used most recently.
struct SelectDeviceIntent: WidgetConfigurationIntent {
  static var title: LocalizedStringResource = "Choose Device"
  static var description = IntentDescription("Pick the JetKVM this widget shows.")

  @Parameter(title: "Device")
  var device: DeviceEntity?

  init() {}
}
