import ActivityKit
import Foundation

struct KVMConnectionAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var isConnected: Bool
    var latencyMs: Int
    var connectionTypeName: String
    var statusMessage: String
  }

  var deviceName: String
  var deviceId: String
}
 