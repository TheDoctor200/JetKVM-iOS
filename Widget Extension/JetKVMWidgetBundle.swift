import SwiftUI
import WidgetKit

@main
struct JetKVMWidgetBundle: WidgetBundle {
  var body: some Widget {
    DeviceWidget()
    DevicesOverviewWidget()
    KVMConnectionLiveActivity()
  }
}
