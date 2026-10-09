import GameController
import Foundation

@MainActor
class GameControllerService: ObservableObject {
    static let shared = GameControllerService()
    
    @Published var isVirtualControllerConnected = false
    private var virtualController: GCVirtualController?
    private weak var manager: WebRTCManager?
    
    func connectVirtualController(manager: WebRTCManager) {
        self.manager = manager
        guard virtualController == nil else { return }
        
        let config = GCVirtualController.Configuration()
        config.elements = [
            GCInputButtonA, GCInputButtonB,
            GCInputButtonX, GCInputButtonY,
            GCInputDirectionPad
        ]
        
        let controller = GCVirtualController(configuration: config)
        self.virtualController = controller
        
        controller.connect()
        isVirtualControllerConnected = true
        
        // Listen for controller connections to map inputs
        NotificationCenter.default.addObserver(self, selector: #selector(controllerDidConnect(_:)), name: .GCControllerDidConnect, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(controllerDidDisconnect(_:)), name: .GCControllerDidDisconnect, object: nil)
    }
    
    func disconnectVirtualController() {
        virtualController?.disconnect()
        virtualController = nil
        isVirtualControllerConnected = false
        NotificationCenter.default.removeObserver(self)
    }
    
    @objc private func controllerDidConnect(_ notification: Notification) {
        guard let controller = notification.object as? GCController else { return }
        guard let gamepad = controller.extendedGamepad else { return }
        
        gamepad.buttonA.valueChangedHandler = { [weak self] _, _, pressed in
            self?.sendKey(.space, pressed: pressed)
        }
        gamepad.buttonB.valueChangedHandler = { [weak self] _, _, pressed in
            self?.sendKey(.escape, pressed: pressed)
        }
        gamepad.buttonX.valueChangedHandler = { [weak self] _, _, pressed in
            self?.sendKey(.enter, pressed: pressed)
        }
        gamepad.buttonY.valueChangedHandler = { [weak self] _, _, pressed in
            self?.sendKey(.backspace, pressed: pressed)
        }
        
        gamepad.dpad.up.valueChangedHandler = { [weak self] _, _, pressed in
            self?.sendKey(.upArrow, pressed: pressed)
        }
        gamepad.dpad.down.valueChangedHandler = { [weak self] _, _, pressed in
            self?.sendKey(.downArrow, pressed: pressed)
        }
        gamepad.dpad.left.valueChangedHandler = { [weak self] _, _, pressed in
            self?.sendKey(.leftArrow, pressed: pressed)
        }
        gamepad.dpad.right.valueChangedHandler = { [weak self] _, _, pressed in
            self?.sendKey(.rightArrow, pressed: pressed)
        }
    }
    
    @objc private func controllerDidDisconnect(_ notification: Notification) {
        // Handle disconnect if needed
    }
    
    private func sendKey(_ key: HIDKeyCode, pressed: Bool) {
        guard let manager = manager else { return }
        // We can send press/release directly instead of full keyboardReport if firmware supports it,
        // Wait, KeyboardSender sends keyboardReport.
        // Actually, HIDService has keypressReport(key:pressed:)! Let's check.
        manager.sendHIDData(HIDService.keypressReport(key: key, pressed: pressed))
    }
}
