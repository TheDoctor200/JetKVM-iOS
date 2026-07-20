import SwiftUI
import WebRTC

@main
struct AppDefinition: App {
  init() {
    RTCInitializeSSL()
  }

  var body: some Scene {
    WindowGroup {
      ContentView()
    }
  }
}
