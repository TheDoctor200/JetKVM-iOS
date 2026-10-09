import Foundation

/// Curated set of symbols offered when naming a device.
///
/// Deliberately narrow and hardware-flavoured: the point is to tell one machine
/// apart from another at a glance in the list, not to browse every symbol Apple
/// ships. Grouping keeps the picker scannable.
///
/// Every symbol here ships in iOS 17, the app's deployment target, so none of
/// them fall back to a blank tile on the oldest supported release.
enum DeviceIcon {
  struct Group: Identifiable {
    var id: String { name }
    var name: String
    var symbols: [String]
  }

  static let groups: [Group] = [
    Group(name: "Servers", symbols: [
      "server.rack", "xserve", "cylinder.split.1x2.fill", "square.stack.3d.up.fill",
      "internaldrive.fill", "externaldrive.fill",
      "externaldrive.connected.to.line.below.fill", "opticaldiscdrive.fill"
    ]),
    Group(name: "Computers", symbols: [
      "desktopcomputer", "macpro.gen3.fill", "macmini.fill", "macstudio.fill",
      "laptopcomputer", "pc", "display", "display.2"
    ]),
    Group(name: "Network", symbols: [
      "network", "wifi.router.fill", "airport.extreme", "cable.connector",
      "point.3.filled.connected.trianglepath.dotted", "antenna.radiowaves.left.and.right",
      "globe", "cloud.fill", "lock.shield.fill", "network.badge.shield.half.filled"
    ]),
    Group(name: "Chips & Power", symbols: [
      "cpu.fill", "memorychip.fill", "gearshape.2.fill", "powerplug.fill",
      "powercord.fill", "bolt.fill", "fan.fill", "sensor.fill"
    ]),
    Group(name: "Workbench", symbols: [
      "terminal.fill", "chevron.left.forwardslash.chevron.right", "keyboard.fill",
      "cursorarrow.rays", "ladybug.fill", "gamecontroller.fill", "appletv.fill", "homekit"
    ])
  ]

  static var allSymbols: [String] { groups.flatMap(\.symbols) }
}
