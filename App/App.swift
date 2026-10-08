import SwiftUI
import WebRTC

class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock = UIInterfaceOrientationMask.all

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return AppDelegate.orientationLock
    }
}


@main
struct AppDefinition: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

  init() {
    RTCInitializeSSL()
  }

  var body: some Scene {
    WindowGroup {
      ContentView()
    }
  }
}
