import Foundation
import WebRTC

enum ConnectionState: Equatable {
  case idle
  case connecting
  case connected
  case disconnected
  case failed(String)
}

@Observable
class WebRTCManager: NSObject {
  var connectionState: ConnectionState = .idle
  var videoTrack: RTCVideoTrack?
  var isHIDReady = false
  var latencyMs: Int = 0

  let rpc = JSONRPCService()

  private var peerConnection: RTCPeerConnection?
  private var webSocketTask: URLSessionWebSocketTask?
  private var hidChannel: RTCDataChannel?
  private var hidUnreliableChannel: RTCDataChannel?
  private var terminalChannel: RTCDataChannel?
  private static let factory: RTCPeerConnectionFactory = {
    RTCInitializeSSL()
    return RTCPeerConnectionFactory(
      encoderFactory: RTCDefaultVideoEncoderFactory(),
      decoderFactory: RTCDefaultVideoDecoderFactory()
    )
  }()

  private var onTerminalData: ((String) -> Void)?
  private var pingTimer: Timer?
  private var pingStart: Date?

  func connect(to device: KVMDevice, onTerminalData: @escaping (String) -> Void) {
    guard let url = device.signalingURL else {
      connectionState = .failed("Invalid device URL")
      return
    }
    self.onTerminalData = onTerminalData
    connectionState = .connecting
    setupPeerConnection()
    connectSignaling(url: url, device: device)
  }

  func disconnect() {
    pingTimer?.invalidate()
    pingTimer = nil
    webSocketTask?.cancel()
    webSocketTask = nil
    peerConnection?.close()
    peerConnection = nil
    videoTrack = nil
    isHIDReady = false
    connectionState = .idle
  }

  // MARK: - HID Sending

  func sendHIDData(_ data: Data, reliable: Bool = true) {
    guard isHIDReady else { return }
    let channel = reliable ? hidChannel : hidUnreliableChannel
    guard let ch = channel, ch.readyState == .open else { return }
    let buffer = RTCDataBuffer(data: data, isBinary: true)
    ch.sendData(buffer)
  }

  func sendPointer(x: Int32, y: Int32, buttons: HIDService.MouseButton) {
    let data = HIDService.pointerReport(x: x, y: y, buttons: buttons)
    sendHIDData(data, reliable: !buttons.isEmpty)
  }

  func sendMouse(dx: Int8, dy: Int8, buttons: HIDService.MouseButton) {
    let data = HIDService.mouseReport(dx: dx, dy: dy, buttons: buttons)
    sendHIDData(data, reliable: false)
  }

  func sendWheel(y: Int8, x: Int8 = 0) {
    sendHIDData(HIDService.wheelReport(y: y, x: x))
  }

  func sendKeyboard(modifier: HIDService.ModifierKey, keys: [UInt8]) {
    sendHIDData(HIDService.keyboardReport(modifier: modifier, keys: keys))
  }

  func sendKeyboardRelease() {
    sendHIDData(HIDService.keyboardRelease())
  }

  func sendToTerminal(_ text: String) {
    guard let channel = terminalChannel, channel.readyState == .open,
          let data = text.data(using: .utf8) else { return }
    channel.sendData(RTCDataBuffer(data: data, isBinary: false))
  }

  // MARK: - Private Setup

  private func setupPeerConnection() {
    let config = RTCConfiguration()
    config.sdpSemantics = .unifiedPlan
    config.continualGatheringPolicy = .gatherContinually

    let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    peerConnection = WebRTCManager.factory.peerConnection(
      with: config,
      constraints: constraints,
      delegate: self
    )

    // Video transceiver (receive only)
    let transInit = RTCRtpTransceiverInit()
    transInit.direction = .recvOnly
    peerConnection?.addTransceiver(of: .video, init: transInit)

    // Data channels
    let rpcConfig = RTCDataChannelConfiguration()
    if let rpcChannel = peerConnection?.dataChannel(forLabel: "rpc", configuration: rpcConfig) {
      rpcChannel.delegate = self
      rpc.setChannel(rpcChannel) { [weak self] method, params in
        self?.handleRPCNotification(method: method, params: params)
      }
    }

    let hidConfig = RTCDataChannelConfiguration()
    hidChannel = peerConnection?.dataChannel(forLabel: "hidrpc", configuration: hidConfig)
    hidChannel?.delegate = self

    let hidUnreliableConfig = RTCDataChannelConfiguration()
    hidUnreliableConfig.isOrdered = true
    hidUnreliableConfig.maxRetransmits = 0
    hidUnreliableChannel = peerConnection?.dataChannel(
      forLabel: "hidrpc-unreliable-ordered",
      configuration: hidUnreliableConfig
    )

    let termConfig = RTCDataChannelConfiguration()
    terminalChannel = peerConnection?.dataChannel(forLabel: "terminal", configuration: termConfig)
    terminalChannel?.delegate = self
  }

  private func connectSignaling(url: URL, device: KVMDevice) {
    var request = URLRequest(url: url)
    if device.connectionType == .cloud {
      // Attach session cookies for cloud auth
      if let cookies = HTTPCookieStorage.shared.cookies(for: URL(string: "https://cloud.jetkvm.com")!) {
        let headers = HTTPCookie.requestHeaderFields(with: cookies)
        for (key, value) in headers {
          request.setValue(value, forHTTPHeaderField: key)
        }
      }
    }

    let session = URLSession(configuration: .default)
    webSocketTask = session.webSocketTask(with: request)
    webSocketTask?.resume()
    receiveSignalingMessage()

    // Create and send offer after a short delay
    Task {
      try? await Task.sleep(nanoseconds: 100_000_000)
      await createAndSendOffer()
    }
  }

  private func createAndSendOffer() async {
    guard let pc = peerConnection else { return }
    let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    do {
      let offer = try await pc.offer(for: constraints)
      try await pc.setLocalDescription(offer)
      let msg: [String: Any] = ["type": "offer", "sd": offer.sdp]
      sendSignalingMessage(msg)
    } catch {
      await MainActor.run { connectionState = .failed(error.localizedDescription) }
    }
  }

  private func receiveSignalingMessage() {
    webSocketTask?.receive { [weak self] result in
      switch result {
      case .success(let message):
        self?.handleSignalingMessage(message)
        self?.receiveSignalingMessage()
      case .failure(let error):
        if self?.connectionState != .connected {
          DispatchQueue.main.async {
            self?.connectionState = .failed(error.localizedDescription)
          }
        }
      }
    }
  }

  private func handleSignalingMessage(_ message: URLSessionWebSocketTask.Message) {
    var jsonData: Data?
    switch message {
    case .string(let str): jsonData = str.data(using: .utf8)
    case .data(let data): jsonData = data
    @unknown default: break
    }

    guard let data = jsonData,
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let type_ = json["type"] as? String else { return }

    switch type_ {
    case "answer":
      guard let sdpStr = json["sd"] as? String else { return }
      let answer = RTCSessionDescription(type: .answer, sdp: sdpStr)
      peerConnection?.setRemoteDescription(answer) { _ in }

    case "new-ice-candidate":
      if let candidateDict = json["candidate"] as? [String: Any],
         let sdp = candidateDict["candidate"] as? String {
        let sdpMid = candidateDict["sdpMid"] as? String
        let sdpMLineIndex = candidateDict["sdpMLineIndex"] as? Int32 ?? 0
        let candidate = RTCIceCandidate(sdp: sdp, sdpMLineIndex: sdpMLineIndex, sdpMid: sdpMid)
        peerConnection?.add(candidate) { _ in }
      }

    case "device-metadata":
      break // Informational

    default:
      break
    }
  }

  private func sendSignalingMessage(_ msg: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: msg),
          let str = String(data: data, encoding: .utf8) else { return }
    webSocketTask?.send(.string(str)) { _ in }
  }

  private func handleRPCNotification(method: String, params: Any?) {
  }

  private func startPingTimer() {
    pingTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
      self?.measureLatency()
    }
  }

  private func measureLatency() {
    pingStart = Date()
    Task {
      _ = try? await rpc.ping()
      if let start = pingStart {
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        await MainActor.run { self.latencyMs = ms }
      }
    }
  }
}

// MARK: - RTCPeerConnectionDelegate

extension WebRTCManager: RTCPeerConnectionDelegate {
  func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}

  func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
    if let track = stream.videoTracks.first {
      DispatchQueue.main.async { self.videoTrack = track }
    }
  }

  func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}

  func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}

  func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
    DispatchQueue.main.async {
      switch newState {
      case .connected, .completed:
        self.connectionState = .connected
        self.startPingTimer()
      case .failed:
        self.connectionState = .failed("ICE connection failed")
      case .disconnected:
        self.connectionState = .disconnected
      default:
        break
      }
    }
  }

  func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}

  func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
    let msg: [String: Any] = [
      "type": "new-ice-candidate",
      "candidate": [
        "candidate": candidate.sdp,
        "sdpMid": candidate.sdpMid as Any,
        "sdpMLineIndex": candidate.sdpMLineIndex
      ]
    ]
    sendSignalingMessage(msg)
  }

  func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}

  func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
    switch dataChannel.label {
    case "rpc":
      rpc.setChannel(dataChannel) { [weak self] method, params in
        self?.handleRPCNotification(method: method, params: params)
      }
    case "hidrpc":
      hidChannel = dataChannel
      hidChannel?.delegate = self
    case "hidrpc-unreliable-ordered":
      hidUnreliableChannel = dataChannel
    case "terminal":
      terminalChannel = dataChannel
      terminalChannel?.delegate = self
    default:
      break
    }
  }
}

// MARK: - RTCDataChannelDelegate

extension WebRTCManager: RTCDataChannelDelegate {
  func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
    if dataChannel.label == "hidrpc" && dataChannel.readyState == .open {
      let handshake = HIDService.handshake()
      let buffer = RTCDataBuffer(data: handshake, isBinary: true)
      dataChannel.sendData(buffer)
    }
  }

  func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
    if dataChannel.label == "rpc" {
      rpc.receive(data: buffer.data)
    } else if dataChannel.label == "hidrpc" {
      handleHIDResponse(buffer.data)
    } else if dataChannel.label == "terminal" {
      if let text = String(data: buffer.data, encoding: .utf8) {
        DispatchQueue.main.async { self.onTerminalData?(text) }
      }
    }
  }

  private func handleHIDResponse(_ data: Data) {
    guard let type = data.first else { return }
    if type == HIDService.MessageType.handshake.rawValue {
      DispatchQueue.main.async { self.isHIDReady = true }
    }
  }
}
